import Foundation
import NIOCore
import NIOPosix
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// SOCKS5 上游代理（无认证 / 用户名密码认证）
final class SOCKS5Dialer: Dialer {
    private let group: EventLoopGroup
    private let proxyHost: String
    private let proxyPort: Int
    private let username: String
    private let password: String

    init(group: EventLoopGroup, host: String, port: Int, username: String, password: String) throws {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, (1...65535).contains(port) else {
            throw DialerError.invalidConfig("SOCKS5 代理地址无效")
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
            try await negotiate(channel: channel, reader: reader, targetHost: host, targetPort: port)
            let leftover = try await reader.detach(from: channel).get()
            return DialedConnection(channel: channel, leftover: leftover)
        } catch {
            channel.close(promise: nil)
            throw error
        }
    }

    private func negotiate(channel: Channel, reader: ByteStreamReader, targetHost: String, targetPort: Int) async throws {
        let useAuth = !username.isEmpty

        // 1. 问候
        var greeting: [UInt8] = [0x05, useAuth ? 0x02 : 0x01, 0x00]
        if useAuth { greeting.append(0x02) }
        try await channel.writeBytes(greeting).get()

        let methodBytes = try await reader.read(count: 2, on: channel).get().bytesArray()
        guard methodBytes.count == 2, methodBytes[0] == 0x05 else {
            throw DialerError.socks5NegotiationFailed("服务端不支持 SOCKS5")
        }
        switch methodBytes[1] {
        case 0x00:
            break
        case 0x02:
            guard useAuth else {
                throw DialerError.socks5NegotiationFailed("代理要求用户名密码，但未填写")
            }
            let userBytes = Array(username.utf8)
            let passBytes = Array(password.utf8)
            guard userBytes.count <= 255, passBytes.count <= 255 else {
                throw DialerError.socks5NegotiationFailed("用户名或密码过长")
            }
            var auth: [UInt8] = [0x01, UInt8(userBytes.count)]
            auth.append(contentsOf: userBytes)
            auth.append(UInt8(passBytes.count))
            auth.append(contentsOf: passBytes)
            try await channel.writeBytes(auth).get()
            let authReply = try await reader.read(count: 2, on: channel).get().bytesArray()
            guard authReply.count == 2, authReply[1] == 0x00 else {
                throw DialerError.socks5NegotiationFailed("用户名或密码错误")
            }
        default:
            throw DialerError.socks5NegotiationFailed("不支持的认证方式（0x\(String(methodBytes[1], radix: 16))）")
        }

        // 2. CONNECT
        var request: [UInt8] = [0x05, 0x01, 0x00]
        request.append(contentsOf: Self.encodeAddress(targetHost))
        request.append(UInt8((targetPort >> 8) & 0xFF))
        request.append(UInt8(targetPort & 0xFF))
        try await channel.writeBytes(request).get()

        let header = try await reader.read(count: 4, on: channel).get().bytesArray()
        guard header.count == 4, header[0] == 0x05 else {
            throw DialerError.socks5NegotiationFailed("应答格式错误")
        }
        guard header[1] == 0x00 else {
            throw DialerError.socks5NegotiationFailed("目标不可达（code 0x\(String(header[1], radix: 16))）")
        }
        switch header[3] {
        case 0x01:
            _ = try await reader.read(count: 4 + 2, on: channel).get()
        case 0x04:
            _ = try await reader.read(count: 16 + 2, on: channel).get()
        case 0x03:
            let lengthByte = try await reader.read(count: 1, on: channel).get().bytesArray()
            let length = Int(lengthByte.first ?? 0)
            _ = try await reader.read(count: length + 2, on: channel).get()
        default:
            throw DialerError.socks5NegotiationFailed("未知地址类型")
        }
    }

    private static func encodeAddress(_ host: String) -> [UInt8] {
        var ipv4 = in_addr()
        if inet_pton(AF_INET, host, &ipv4) == 1 {
            let bytes = withUnsafeBytes(of: &ipv4.s_addr) { Array($0) }
            return [0x01] + bytes
        }
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, host, &ipv6) == 1 {
            let bytes = withUnsafeBytes(of: &ipv6) { Array($0) }
            return [0x04] + bytes
        }
        let domain = Array(host.utf8)
        return [0x03, UInt8(domain.count)] + domain
    }

    func close() {}
}
