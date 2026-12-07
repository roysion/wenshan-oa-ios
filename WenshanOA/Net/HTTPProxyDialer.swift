import Foundation
import NIOCore
import NIOPosix

/// HTTP 上游代理（CONNECT 隧道）
final class HTTPProxyDialer: Dialer {
    private let group: EventLoopGroup
    private let proxyHost: String
    private let proxyPort: Int
    private let username: String
    private let password: String

    init(group: EventLoopGroup, host: String, port: Int, username: String, password: String) throws {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, (1...65535).contains(port) else {
            throw DialerError.invalidConfig("HTTP 代理地址无效")
        }
        self.group = group
        self.proxyHost = trimmed
        self.proxyPort = port
        self.username = username
        self.password = password
    }

    func connect(to host: String, port: Int) async throws -> DialedConnection {
        let channel = try await ClientBootstrap(group: group)
            .connectTimeout(.seconds(20))
            .connect(host: proxyHost, port: proxyPort)
            .get()

        let reader = ByteStreamReader()
        do {
            try await channel.pipeline.addHandler(reader).get()

            var head = "CONNECT \(host):\(port) HTTP/1.1\r\nHost: \(host):\(port)\r\n"
            if !username.isEmpty {
                let token = Data("\(username):\(password)".utf8).base64EncodedString()
                head += "Proxy-Authorization: Basic \(token)\r\n"
            }
            head += "Proxy-Connection: keep-alive\r\n\r\n"
            try await channel.writeBytes(Array(head.utf8)).get()

            let responseHead = try await reader.read(until: Data("\r\n\r\n".utf8), on: channel).get().stringValue()
            let firstLine = responseHead.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.components(separatedBy: " ")
            guard parts.count >= 2, let code = Int(parts[1]) else {
                throw DialerError.httpProxyFailed("应答格式错误：\(firstLine)")
            }
            guard code == 200 else {
                throw DialerError.httpProxyFailed("代理返回 HTTP \(code)")
            }

            let leftover = try await reader.detach(from: channel).get()
            return DialedConnection(channel: channel, leftover: leftover)
        } catch {
            channel.close(promise: nil)
            throw error
        }
    }

    func close() {}
}
