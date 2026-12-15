import Foundation

struct OAAccount: Codable, Identifiable, Equatable {
    let id: String
    var username: String
    var displayName: String
    var orgName: String
    var host: String
    var port: Int
    var addedAt: Date
}

/// 多账号：本地保存账号清单 + 每个账号的 Cookie 归档，切换时恢复登录态
final class AccountStore {
    static let shared = AccountStore()

    private let accountsKey = "oa.accounts"
    private let currentKey = "oa.accounts.current"

    private(set) var accounts: [OAAccount] = []
    private(set) var currentID: String?

    private init() {
        if let data = UserDefaults.standard.data(forKey: accountsKey),
           let list = try? JSONDecoder().decode([OAAccount].self, from: data) {
            accounts = list
        }
        currentID = UserDefaults.standard.string(forKey: currentKey)
    }

    /// 登录成功后登记账号
    @discardableResult
    func upsert(username: String, displayName: String, orgName: String, host: String, port: Int) -> OAAccount {
        if let index = accounts.firstIndex(where: { $0.username == username && $0.host == host && $0.port == port }) {
            accounts[index].displayName = displayName
            accounts[index].orgName = orgName
            currentID = accounts[index].id
            persist()
            archiveCookies(for: accounts[index].id)
            return accounts[index]
        }
        let account = OAAccount(
            id: UUID().uuidString,
            username: username,
            displayName: displayName,
            orgName: orgName,
            host: host,
            port: port,
            addedAt: Date()
        )
        accounts.append(account)
        currentID = account.id
        persist()
        archiveCookies(for: account.id)
        return account
    }

    /// 只在登录页切换「当前账号」标记，不恢复 Cookie
    func markCurrent(accountID: String) {
        guard accounts.contains(where: { $0.id == accountID }) else { return }
        currentID = accountID
        persist()
    }

    func archiveCurrentCookiesIfPossible() {
        if let currentID {
            archiveCookies(for: currentID)
        }
    }

    func updateCurrentProfile(displayName: String, orgName: String) {
        guard let currentID, let index = accounts.firstIndex(where: { $0.id == currentID }) else { return }
        accounts[index].displayName = displayName
        if !orgName.isEmpty { accounts[index].orgName = orgName }
        persist()
    }

    /// 把当前会话 Cookie 存到指定账号
    func archiveCookies(for accountID: String) {
        let cookies = HTTPCookieStorage.shared.cookies ?? []
        let properties = cookies.map { cookie -> [String: Any] in
            guard let raw = cookie.properties else { return [:] }
            var serialized: [String: Any] = [:]
            for (key, value) in raw {
                if let date = value as? Date {
                    serialized[key.rawValue] = ["__date__": date.timeIntervalSince1970]
                } else if value is String || value is NSNumber {
                    serialized[key.rawValue] = value
                }
            }
            return serialized
        }
        guard let data = try? JSONSerialization.data(withJSONObject: properties) else { return }
        let text = data.base64EncodedString()
        KeychainStore.setString(text, rawKey: "oa.cookies." + accountID)
    }

    /// 切换到指定账号：恢复其 Cookie；返回 false 表示没有可用会话（需要重新登录）
    func switchTo(accountID: String) -> Bool {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return false }
        if let currentID, currentID != accountID {
            archiveCookies(for: currentID)
        }
        currentID = accountID
        persist()

        AppSettings.shared.server.host = account.host
        AppSettings.shared.server.port = account.port
        AppSettings.shared.server.unitCode = AppSettings.shared.cachedUnitCode(host: account.host, port: account.port) ?? ""

        guard let text = KeychainStore.string(rawKey: "oa.cookies." + accountID),
              let data = Data(base64Encoded: text),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return false
        }
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        for properties in list {
            var dict: [HTTPCookiePropertyKey: Any] = [:]
            for (key, value) in properties {
                if let wrapper = value as? [String: Any], let timestamp = wrapper["__date__"] as? Double {
                    dict[HTTPCookiePropertyKey(key)] = Date(timeIntervalSince1970: timestamp)
                } else {
                    dict[HTTPCookiePropertyKey(key)] = value
                }
            }
            if let cookie = HTTPCookie(properties: dict) {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
        return !(HTTPCookieStorage.shared.cookies?.isEmpty ?? true)
    }

    func remove(_ accountID: String) {
        accounts.removeAll { $0.id == accountID }
        KeychainStore.setString("", rawKey: "oa.cookies." + accountID)
        if currentID == accountID { currentID = accounts.first?.id }
        persist()
    }

    func account(for id: String) -> OAAccount? {
        accounts.first { $0.id == id }
    }

    var currentAccount: OAAccount? {
        guard let currentID else { return accounts.last }
        return account(for: currentID)
    }

    /// 账号密码存钥匙串：精确 key（账号@IP:端口）+ 用户名级兜底 key
    /// 切换内外网地址时端口会变，用户名级兜底能保证密码仍能取到
    func savePassword(_ password: String, for account: OAAccount) {
        guard !password.isEmpty else { return }
        KeychainStore.setString(password, rawKey: passwordKey(account))
        KeychainStore.setString(password, rawKey: userPasswordKey(account.username))
    }

    func password(for account: OAAccount) -> String? {
        let exact = KeychainStore.string(rawKey: passwordKey(account)) ?? ""
        let byUser = KeychainStore.string(rawKey: userPasswordKey(account.username)) ?? ""
        if !exact.isEmpty {
            // 顺手补齐用户名级索引
            if byUser.isEmpty { KeychainStore.setString(exact, rawKey: userPasswordKey(account.username)) }
            return exact
        }
        if !byUser.isEmpty {
            // 顺手补齐该账号的精确 key（地址/端口变过也能命中）
            KeychainStore.setString(byUser, rawKey: passwordKey(account))
            return byUser
        }
        return nil
    }

    func removePassword(for account: OAAccount) {
        KeychainStore.setString("", rawKey: passwordKey(account))
        KeychainStore.setString("", rawKey: userPasswordKey(account.username))
    }

    func passwordKey(username: String, host: String, port: Int) -> String {
        "oa.password.\(username)@\(host):\(port)"
    }

    private func passwordKey(_ account: OAAccount) -> String {
        passwordKey(username: account.username, host: account.host, port: account.port)
    }

    private func userPasswordKey(_ username: String) -> String {
        "oa.password.user.\(username)"
    }

    /// 重建密码索引：把「账号@IP:端口」级密码同步成「用户名」级，反之亦然
    /// 解决切换内外网地址/端口后密码找不到、以及老版本账号只有精确 key 的问题
    func rebuildPasswordIndex() {
        let keys = KeychainStore.accounts(withPrefix: "oa.password.")
        var userValues: [String: String] = [:]
        for key in keys where !key.hasPrefix("oa.password.user.") {
            guard let atIndex = key.lastIndex(of: "@") else { continue }
            let username = String(key[key.index(key.startIndex, offsetBy: "oa.password.".count)..<atIndex])
            guard !username.isEmpty else { continue }
            if let value = KeychainStore.string(rawKey: key), !value.isEmpty {
                userValues[username] = value
            }
        }
        for (username, value) in userValues {
            KeychainStore.setString(value, rawKey: userPasswordKey(username))
        }
        // 反向：用户名级有值的，补齐每个账号的精确 key
        for account in accounts {
            if let exact = KeychainStore.string(rawKey: passwordKey(account)), !exact.isEmpty {
                KeychainStore.setString(exact, rawKey: userPasswordKey(account.username))
            } else if let byUser = KeychainStore.string(rawKey: userPasswordKey(account.username)), !byUser.isEmpty {
                KeychainStore.setString(byUser, rawKey: passwordKey(account))
            }
        }
    }

    /// 把旧版本的全局密码迁移到当前账号，然后清掉旧值
    func migrateLegacyPasswordIfNeeded() {
        let legacy = AppSettings.shared.savedPassword
        if !legacy.isEmpty {
            if let account = currentAccount, password(for: account) == nil {
                savePassword(legacy, for: account)
            }
            AppSettings.shared.savedPassword = ""
            AppSettings.shared.biometricsEnabled = false
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: accountsKey)
        }
        UserDefaults.standard.set(currentID, forKey: currentKey)
    }
}
