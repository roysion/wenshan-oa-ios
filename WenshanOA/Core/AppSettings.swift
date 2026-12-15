import Foundation

/// 代理模式
enum ProxyMode: String, CaseIterable, Codable {
    case direct
    case socks5
    case http
    case ssh

    var title: String {
        switch self {
        case .direct: return "直连"
        case .socks5: return "SOCKS5"
        case .http: return "HTTP 代理"
        case .ssh: return "SSH 隧道"
        }
    }

    var detail: String {
        switch self {
        case .direct: return "不加代理，直接连接 OA 服务器（仅当 OA 在本机可直连时使用）"
        case .socks5: return "通过 SOCKS5 代理访问内网，例如 ssh -D 建立的本地 SOCKS"
        case .http: return "通过 HTTP 代理（CONNECT）访问内网"
        case .ssh: return "App 内建 SSH 客户端，登录跳板机后动态转发"
        }
    }
}

/// OA 服务端配置
struct OAServerConfig: Codable, Equatable {
    var host: String = "59.216.223.139"
    var port: Int = 7063
    var unitCode: String = "wszjyjoa"

    var authority: String { "\(host):\(port)" }
    var baseURLString: String { "http://\(host):\(port)" }
}

/// 代理/隧道配置（密码类字段存钥匙串，不在这里）
struct ProxyConfig: Codable, Equatable {
    var mode: ProxyMode = .direct

    var socksHost: String = ""
    var socksPort: Int = 1080
    var socksUsername: String = ""

    var httpHost: String = ""
    var httpPort: Int = 8080
    var httpUsername: String = ""

    var sshHost: String = ""
    var sshPort: Int = 22
    var sshUsername: String = ""
    var sshUsePrivateKey: Bool = false

    var socksPassword: String {
        get { KeychainStore.string(for: .socksPassword) ?? "" }
        set { KeychainStore.setString(newValue, for: .socksPassword) }
    }

    var httpPassword: String {
        get { KeychainStore.string(for: .httpPassword) ?? "" }
        set { KeychainStore.setString(newValue, for: .httpPassword) }
    }

    var sshPassword: String {
        get { KeychainStore.string(for: .sshPassword) ?? "" }
        set { KeychainStore.setString(newValue, for: .sshPassword) }
    }

    var sshPrivateKey: String {
        get { KeychainStore.string(for: .sshPrivateKey) ?? "" }
        set { KeychainStore.setString(newValue, for: .sshPrivateKey) }
    }

    var sshKeyPassphrase: String {
        get { KeychainStore.string(for: .sshKeyPassphrase) ?? "" }
        set { KeychainStore.setString(newValue, for: .sshKeyPassphrase) }
    }

    var isConfigured: Bool {
        switch mode {
        case .direct:
            return true
        case .socks5:
            return !socksHost.trimmingCharacters(in: .whitespaces).isEmpty && socksPort > 0
        case .http:
            return !httpHost.trimmingCharacters(in: .whitespaces).isEmpty && httpPort > 0
        case .ssh:
            return !sshHost.trimmingCharacters(in: .whitespaces).isEmpty && sshPort > 0 && !sshUsername.isEmpty
        }
    }
}

/// 全局设置（UserDefaults + Keychain）
final class AppSettings {
    static let shared = AppSettings()

    private enum Keys {
        static let rememberPassword = "oa.rememberPassword"
        static let server = "oa.server"
        static let proxy = "oa.proxy"
        static let username = "oa.username"
        static let pageZoom = "oa.pageZoom"
        static let autoFillBiometrics = "oa.biometrics"
        static let hasSession = "oa.hasSession"
        static let autoUnitCode = "oa.autoUnitCode"
    }

    private let defaults = UserDefaults.standard

    var server: OAServerConfig {
        didSet { persist(server, Keys.server) }
    }

    var proxy: ProxyConfig {
        didSet { persist(proxy, Keys.proxy) }
    }

    var username: String {
        didSet { defaults.set(username, forKey: Keys.username) }
    }

    /// 网页缩放（0.5 ~ 1.5）
    var pageZoom: Double {
        didSet { defaults.set(pageZoom, forKey: Keys.pageZoom) }
    }

    /// 是否允许 Face ID 解锁已保存的账号密码
    var biometricsEnabled: Bool {
        didSet { defaults.set(biometricsEnabled, forKey: Keys.autoFillBiometrics) }
    }

    /// 登录后是否记住密码（默认开，所有账号一致）
    var rememberPassword: Bool {
        get {
            if defaults.object(forKey: Keys.rememberPassword) == nil { return true }
            return defaults.bool(forKey: Keys.rememberPassword)
        }
        set { defaults.set(newValue, forKey: Keys.rememberPassword) }
    }

    /// 是否自动从登录页识别机构码（默认开）
    var autoUnitCode: Bool {
        get {
            if defaults.object(forKey: Keys.autoUnitCode) == nil { return true }
            return defaults.bool(forKey: Keys.autoUnitCode)
        }
        set { defaults.set(newValue, forKey: Keys.autoUnitCode) }
    }

    /// 按服务器（host:port）缓存识别到的机构码
    func cachedUnitCode(host: String, port: Int) -> String? {
        let map = defaults.dictionary(forKey: "oa.unitCodes") as? [String: String] ?? [:]
        return map["\(host):\(port)"]
    }

    func cacheUnitCode(_ code: String, host: String, port: Int) {
        var map = defaults.dictionary(forKey: "oa.unitCodes") as? [String: String] ?? [:]
        map["\(host):\(port)"] = code
        defaults.set(map, forKey: "oa.unitCodes")
    }

    /// 上次是否成功登录过（用于冷启动免登录，进入后若会话失效会自动退回登录页）
    var hasSession: Bool {
        get { defaults.bool(forKey: Keys.hasSession) }
        set { defaults.set(newValue, forKey: Keys.hasSession) }
    }

    var savedPassword: String {
        get { KeychainStore.string(for: .oaPassword) ?? "" }
        set { KeychainStore.setString(newValue, for: .oaPassword) }
    }

    private init() {
        self.server = AppSettings.load(OAServerConfig.self, Keys.server) ?? OAServerConfig()
        self.proxy = AppSettings.load(ProxyConfig.self, Keys.proxy) ?? ProxyConfig()
        self.username = defaults.string(forKey: Keys.username) ?? ""
        let zoom = defaults.object(forKey: Keys.pageZoom) as? Double ?? 1.0
        self.pageZoom = zoom <= 0 ? 1.0 : zoom
        self.biometricsEnabled = defaults.bool(forKey: Keys.autoFillBiometrics)
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func persist<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
