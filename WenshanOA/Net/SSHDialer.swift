import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import Citadel
import Crypto

/// 内建 SSH 客户端：登录跳板机后做动态转发（direct-tcpip）
final class SSHDialer: Dialer {
    private let group: EventLoopGroup
    private let config: ProxyConfig
    private var client: SSHClient?
    private let lock = NSLock()

    init(group: EventLoopGroup, config: ProxyConfig) throws {
        let host = config.sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, (1...65535).contains(config.sshPort) else {
            throw DialerError.invalidConfig("SSH 跳板机地址无效")
        }
        guard !config.sshUsername.isEmpty else {
            throw DialerError.invalidConfig("SSH 用户名不能为空")
        }
        self.group = group
        self.config = config
    }

    private func authenticationMethod() throws -> SSHAuthenticationMethod {
        if config.sshUsePrivateKey {
            let key = config.sshPrivateKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                throw DialerError.invalidConfig("未填写 SSH 私钥")
            }
            let passphrase = config.sshKeyPassphrase.isEmpty
                ? nil
                : Data(config.sshKeyPassphrase.utf8)

            if let ed25519 = try? Curve25519.Signing.PrivateKey(sshEd25519: key, decryptionKey: passphrase) {
                return .ed25519(username: config.sshUsername, privateKey: ed25519)
            }
            if let rsa = try? Insecure.RSA.PrivateKey(sshRsa: key, decryptionKey: passphrase) {
                return .rsa(username: config.sshUsername, privateKey: rsa)
            }
            throw DialerError.invalidConfig("无法解析 SSH 私钥（支持 OpenSSH 格式的 ed25519 / RSA）")
        }
        return .passwordBased(username: config.sshUsername, password: config.sshPassword)
    }

    private func currentClient() -> SSHClient? {
        lock.lock()
        defer { lock.unlock() }
        return client
    }

    private func store(client newValue: SSHClient?) {
        lock.lock()
        client = newValue
        lock.unlock()
    }

    private func ensureClient() async throws -> SSHClient {
        if let existing = currentClient(), existing.isConnected {
            return existing
        }

        let auth = try authenticationMethod()
        var settings = SSHClientSettings(
            host: config.sshHost.trimmingCharacters(in: .whitespacesAndNewlines),
            port: config.sshPort,
            authenticationMethod: { auth },
            hostKeyValidator: .acceptAnything()
        )
        settings.group = group
        settings.connectTimeout = .seconds(20)
        settings.algorithms = .all

        do {
            let connected = try await SSHClient.connect(to: settings)
            store(client: connected)
            return connected
        } catch {
            throw DialerError.sshFailed(error.localizedDescription)
        }
    }

    func connect(to host: String, port: Int) async throws -> DialedConnection {
        let sshClient = try await ensureClient()
        let originator = try SocketAddress(ipAddress: "127.0.0.1", port: 0)
        let settings = SSHChannelType.DirectTCPIP(
            targetHost: host,
            targetPort: port,
            originatorAddress: originator
        )
        do {
            let channel = try await sshClient.createDirectTCPIPChannel(using: settings) { channel in
                channel.eventLoop.makeSucceededFuture(())
            }
            return DialedConnection(channel: channel, leftover: ByteBuffer())
        } catch {
            store(client: nil)
            throw DialerError.sshFailed("打开转发通道失败：\(error.localizedDescription)")
        }
    }

    func close() {
        let existing = currentClient()
        store(client: nil)
        if let existing {
            Task {
                try? await existing.close()
            }
        }
    }
}
