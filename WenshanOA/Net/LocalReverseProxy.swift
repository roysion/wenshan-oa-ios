import Foundation
import NIOCore
import NIOPosix

/// 本地反向代理：把 `http://127.0.0.1:<port>` 上的请求，通过上游 Dialer 转发给真实的 OA 服务器。
/// 这样无论上游是直连、SOCKS5、HTTP 代理还是 SSH 隧道，WKWebView 都只需要访问本机地址。
final class LocalReverseProxy {
    private let group: EventLoopGroup
    private let originHost: String
    private let originPort: Int
    private let dialer: Dialer

    private var serverChannel: Channel?
    private(set) var port: Int = 0

    var originAuthority: String { "\(originHost):\(originPort)" }
    var localBaseURL: URL? {
        guard port > 0 else { return nil }
        return URL(string: "http://127.0.0.1:\(port)")
    }

    init(group: EventLoopGroup, originHost: String, originPort: Int, dialer: Dialer) {
        self.group = group
        self.originHost = originHost
        self.originPort = originPort
        self.dialer = dialer
    }

    /// 启动本地监听：先尝试固定端口，失败则用系统分配端口
    func start(preferredPort: Int = 18686) throws -> Int {
        let box = LocalPortBox()
        if let channel = try? bind(port: preferredPort, box: box) {
            serverChannel = channel
            port = channel.localAddress?.port ?? preferredPort
            box.port = port
            return port
        }
        let channel = try bind(port: 0, box: box)
        serverChannel = channel
        port = channel.localAddress?.port ?? 0
        box.port = port
        return port
    }

    private func bind(port requestedPort: Int, box: LocalPortBox) throws -> Channel {
        let originHost = self.originHost
        let originPort = self.originPort
        let dialer = self.dialer

        return try ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 128)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.maxMessagesPerRead, value: 16)
            .childChannelInitializer { channel in
                let localBase = "http://127.0.0.1:\(box.port)"
                let handler = RelayClientHandler(
                    dialer: dialer,
                    originHost: originHost,
                    originPort: originPort,
                    localBase: localBase
                )
                return channel.pipeline.addHandler(handler)
            }
            .bind(host: "127.0.0.1", port: requestedPort)
            .wait()
    }

    func stop() {
        if let serverChannel {
            try? serverChannel.close().wait()
        }
        serverChannel = nil
        port = 0
        dialer.close()
    }
}

// MARK: - 客户端 → 源站

final class RelayClientHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer

    private let dialer: Dialer
    private let originHost: String
    private let originPort: Int
    private let localBase: String
    private let originAuthority: String

    private var clientChannel: Channel?
    private var headBuffer = ByteBufferAllocator().buffer(capacity: 0)
    private var pendingBody = ByteBufferAllocator().buffer(capacity: 0)
    private var requestHead: HTTPMessageHead?
    private var upstream: Channel?
    private var piped = false
    private var closed = false

    init(dialer: Dialer, originHost: String, originPort: Int, localBase: String) {
        self.dialer = dialer
        self.originHost = originHost
        self.originPort = originPort
        self.localBase = localBase
        self.originAuthority = "\(originHost):\(originPort)"
    }

    func handlerAdded(context: ChannelHandlerContext) {
        clientChannel = context.channel
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var incoming = self.unwrapInboundIn(data)

        if piped, let upstream {
            upstream.writeAndFlush(incoming, promise: nil)
            return
        }

        if requestHead == nil {
            if headBuffer.readableBytes > 0 {
                headBuffer.writeBuffer(&incoming)
            } else {
                headBuffer = incoming
            }

            if HTTPHeadParser.findHeaderEnd(headBuffer) == nil {
                if headBuffer.readableBytes > 128 * 1024 {
                    respondError(context: context, message: "请求头过大")
                }
                return
            }

            guard let end = HTTPHeadParser.findHeaderEnd(headBuffer),
                  let headText = headBuffer.readString(length: end),
                  var head = HTTPHeadParser.parse(headText) else {
                respondError(context: context, message: "无法解析 HTTP 请求头")
                return
            }
            if headBuffer.readableBytes > 0 {
                pendingBody.writeBuffer(&headBuffer)
            }

            head.rewriteForOrigin(originAuthority)
            requestHead = head
            startDial(context: context, head: head)
        } else {
            pendingBody.writeBuffer(&incoming)
            if piped { flushPending() }
        }
    }

    private func startDial(context: ChannelHandlerContext, head: HTTPMessageHead) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let connection = try await self.dialer.connect(to: self.originHost, port: self.originPort)
                connection.channel.eventLoop.execute {
                    self.attach(connection: connection, head: head)
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.clientChannel?.eventLoop.execute {
                    self.respondError(context: nil, message: message)
                }
            }
        }
    }

    private func attach(connection: DialedConnection, head: HTTPMessageHead) {
        guard let clientChannel, !closed else {
            connection.channel.close(promise: nil)
            return
        }

        let rewriter = RelayUpstreamHandler(
            clientChannel: clientChannel,
            originAuthority: originAuthority,
            localBase: localBase
        )
        connection.channel.pipeline.addHandler(rewriter).whenFailure { _ in
            connection.channel.close(promise: nil)
        }

        var out = connection.channel.allocator.buffer(capacity: 2048)
        out.writeString(head.serialized(startLine: head.serializedStartLine()))
        if pendingBody.readableBytes > 0 {
            out.writeBuffer(&pendingBody)
        }
        connection.channel.writeAndFlush(out, promise: nil)

        upstream = connection.channel
        piped = true

        if connection.leftover.readableBytes > 0 {
            let leftover = connection.leftover
            connection.channel.eventLoop.execute {
                connection.channel.pipeline.fireChannelRead(NIOAny(leftover))
            }
        }
    }

    private func flushPending() {
        guard let upstream, pendingBody.readableBytes > 0 else { return }
        let buffer = pendingBody
        pendingBody.clear()
        upstream.writeAndFlush(buffer, promise: nil)
    }

    private func respondError(context: ChannelHandlerContext?, message: String) {
        guard let channel = clientChannel ?? context?.channel, !closed else { return }
        closed = true
        let body = "<html><meta charset=\"utf-8\"><body style=\"font-family:-apple-system;padding:24px\"><h3>无法连接 OA 服务器</h3><p style=\"color:#666\">\(message)</p><p style=\"color:#999;font-size:13px\">请检查「设置 → 代理」配置，或确认当前网络能否访问内网。</p></body></html>"
        let data = Data(body.utf8)
        var head = "HTTP/1.1 502 Bad Gateway\r\n"
        head += "Content-Type: text/html; charset=utf-8\r\n"
        head += "Content-Length: \(data.count)\r\n"
        head += "Connection: close\r\n\r\n"
        var buffer = channel.allocator.buffer(capacity: head.utf8.count + data.count)
        buffer.writeString(head)
        buffer.writeBytes(data)
        channel.writeAndFlush(buffer).whenComplete { _ in
            channel.close(promise: nil)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        closed = true
        upstream?.close(promise: nil)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        closed = true
        upstream?.close(promise: nil)
        context.close(promise: nil)
    }
}

// MARK: - 源站 → 客户端

final class RelayUpstreamHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer

    private let clientChannel: Channel
    private let originAuthority: String
    private let localBase: String

    private var headBuffer = ByteBufferAllocator().buffer(capacity: 0)
    private var headDone = false

    init(clientChannel: Channel, originAuthority: String, localBase: String) {
        self.clientChannel = clientChannel
        self.originAuthority = originAuthority
        self.localBase = localBase
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var incoming = self.unwrapInboundIn(data)

        if headDone {
            clientChannel.writeAndFlush(incoming, promise: nil)
            return
        }

        if headBuffer.readableBytes > 0 {
            headBuffer.writeBuffer(&incoming)
        } else {
            headBuffer = incoming
        }

        guard HTTPHeadParser.findHeaderEnd(headBuffer) != nil else { return }

        let consumed = HTTPHeadParser.findHeaderEnd(headBuffer) ?? headBuffer.readableBytes
        guard let text = headBuffer.readString(length: consumed) else {
            clientChannel.close(promise: nil)
            return
        }
        var head = HTTPHeadParser.parse(text) ?? HTTPMessageHead(kind: .response(version: "HTTP/1.1", status: "200", reason: "OK"), headers: [])

        // 1xx（如 100 Continue）原样转发，继续等待真正的响应头
        if case .response(_, let status, _) = head.kind, status.hasPrefix("1") {
            var interim = clientChannel.allocator.buffer(capacity: 512)
            interim.writeString(head.serialized(startLine: head.serializedStartLine()))
            clientChannel.writeAndFlush(interim, promise: nil)
            return
        }

        head.rewriteForLocal(originAuthority: originAuthority, localBase: localBase)

        var out = clientChannel.allocator.buffer(capacity: 2048)
        out.writeString(head.serialized(startLine: head.serializedStartLine()))
        if headBuffer.readableBytes > 0 {
            out.writeBuffer(&headBuffer)
        }
        headBuffer.clear()
        headDone = true
        clientChannel.writeAndFlush(out, promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        clientChannel.close(promise: nil)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        clientChannel.close(promise: nil)
        context.close(promise: nil)
    }
}


/// 本地监听端口的可变容器（端口 0 时由系统分配，需要在建立连接时读取真实端口）
final class LocalPortBox: @unchecked Sendable {
    var port: Int = 0
}
