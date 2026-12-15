import Foundation
import NIOCore
import NIOPosix

extension Notification.Name {
    static let proxyStateChanged = Notification.Name("oa.proxy.stateChanged")
}

/// 管理本地反向代理的生命周期，并根据设置选择上游连接方式。
@MainActor
final class ProxyManager {
    static let shared = ProxyManager()

    enum State: Equatable {
        case stopped
        case starting
        case running(port: Int)
        case failed(String)

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }

        var displayText: String {
            switch self {
            case .stopped: return "未启动"
            case .starting: return "正在建立连接…"
            case .running(let port): return "本地代理已就绪 · 端口 \(port)"
            case .failed(let message): return "连接失败：\(message)"
            }
        }
    }

    private(set) var state: State = .stopped {
        didSet {
            NotificationCenter.default.post(name: .proxyStateChanged, object: nil)
        }
    }

    private let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
    private var relay: LocalReverseProxy?
    private var runningKey = ""

    /// 当前配置指纹：服务器地址 + 代理模式与对应参数
    private func configurationKey() -> String {
        let settings = AppSettings.shared
        let proxy = settings.proxy
        let server = "\(settings.server.host):\(settings.server.port)"
        switch proxy.mode {
        case .direct:
            return "direct|\(server)"
        case .socks5:
            return "socks5|\(server)|\(proxy.socksHost):\(proxy.socksPort):\(proxy.socksUsername)"
        case .http:
            return "http|\(server)|\(proxy.httpHost):\(proxy.httpPort):\(proxy.httpUsername)"
        case .ssh:
            return "ssh|\(server)|\(proxy.sshHost):\(proxy.sshPort):\(proxy.sshUsername):\(proxy.sshUsePrivateKey)"
        }
    }

    var baseURL: URL? {
        if case .running(let port) = state {
            return URL(string: "http://127.0.0.1:\(port)")
        }
        return nil
    }

    private init() {}

    @discardableResult
    func startIfNeeded() async throws -> URL {
        if let url = baseURL, runningKey == configurationKey() { return url }
        return try await start()
    }

    @discardableResult
    func start() async throws -> URL {
        stop()
        state = .starting

        let settings = AppSettings.shared
        let config = settings.proxy

        do {
            let dialer = try makeDialer(config: config)
            let relay = LocalReverseProxy(
                group: group,
                originHost: settings.server.host.trimmingCharacters(in: .whitespaces),
                originPort: settings.server.port,
                dialer: dialer
            )
            let port = try await Task.detached(priority: .userInitiated) { () -> Int in
                try relay.start()
            }.value
            self.relay = relay
            self.runningKey = configurationKey()
            state = .running(port: port)
            guard let url = URL(string: "http://127.0.0.1:\(port)") else {
                throw DialerError.connectionFailed("本地代理地址生成失败")
            }
            return url
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            state = .failed(message)
            throw error
        }
    }

    func stop() {
        relay?.stop()
        relay = nil
        runningKey = ""
        if state != .stopped {
            state = .stopped
        }
    }

    func restartAfterSettingsChange() async {
        stop()
        _ = try? await start()
    }

    private func makeDialer(config: ProxyConfig) throws -> Dialer {
        switch config.mode {
        case .direct:
            return DirectDialer(group: group)
        case .socks5:
            return try SOCKS5Dialer(
                group: group,
                host: config.socksHost,
                port: config.socksPort,
                username: config.socksUsername,
                password: config.socksPassword
            )
        case .http:
            return try HTTPProxyDialer(
                group: group,
                host: config.httpHost,
                port: config.httpPort,
                username: config.httpUsername,
                password: config.httpPassword
            )
        case .ssh:
            return try SSHDialer(group: group, config: config)
        }
    }
}
