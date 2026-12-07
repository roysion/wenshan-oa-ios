import Foundation
import NIOCore
import NIOPosix

/// 一条已经建立好的上游连接。
struct DialedConnection {
    let channel: Channel
    /// 握手阶段多读到的字节（正常为空，防御性保留）
    var leftover: ByteBuffer
}

/// 所有上游连接方式（直连 / SOCKS5 / HTTP CONNECT / SSH）的统一抽象。
protocol Dialer: AnyObject {
    func connect(to host: String, port: Int) async throws -> DialedConnection
    func close()
}

enum DialerError: LocalizedError {
    case invalidConfig(String)
    case socks5NegotiationFailed(String)
    case httpProxyFailed(String)
    case sshFailed(String)
    case connectionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidConfig(let m): return m
        case .socks5NegotiationFailed(let m): return "SOCKS5 协商失败：\(m)"
        case .httpProxyFailed(let m): return "HTTP 代理失败：\(m)"
        case .sshFailed(let m): return "SSH 隧道失败：\(m)"
        case .connectionFailed(let m): return "连接失败：\(m)"
        }
    }
}

/// 直连
final class DirectDialer: Dialer {
    private let group: EventLoopGroup

    init(group: EventLoopGroup) {
        self.group = group
    }

    func connect(to host: String, port: Int) async throws -> DialedConnection {
        do {
            let channel = try await ClientBootstrap(group: group)
                .connectTimeout(.seconds(20))
                .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
                .connect(host: host, port: port)
                .get()
            return DialedConnection(channel: channel, leftover: ByteBuffer())
        } catch {
            throw DialerError.connectionFailed("\(host):\(port) \(error.localizedDescription)")
        }
    }

    func close() {}
}

extension Channel {
    /// 写入一段字节并 flush
    func writeBytes(_ bytes: [UInt8]) -> EventLoopFuture<Void> {
        var buffer = self.allocator.buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        return self.writeAndFlush(buffer)
    }

    func writeBuffer(_ buffer: ByteBuffer) -> EventLoopFuture<Void> {
        self.writeAndFlush(buffer)
    }
}
