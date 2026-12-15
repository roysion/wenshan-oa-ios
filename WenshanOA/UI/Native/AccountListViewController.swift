import UIKit

/// 多账号管理：切换 / 添加 / 删除
final class AccountListViewController: UIViewController {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var accounts: [OAAccount] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        AccountStore.shared.rebuildPasswordIndex()
        title = "账号管理"
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "添加账号",
            style: .plain,
            target: self,
            action: #selector(didTapAdd)
        )
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.pinToEdges(of: view)
        reload()
    }

    private func reload() {
        accounts = AccountStore.shared.accounts
        tableView.reloadData()
    }

    @objc private func didTapAdd() {
        AccountStore.shared.archiveCurrentCookiesIfPossible()
        let add = AddAccountViewController()
        let nav = UINavigationController(rootViewController: add)
        present(nav, animated: true)
    }

    private func switchAccount(_ account: OAAccount) {
        let alert = UIAlertController(title: "切换账号", message: "切换到 \(account.displayName.isEmpty ? account.username : account.displayName)？", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "切换", style: .default) { [weak self] _ in
            self?.performSwitch(account)
        })
        present(alert, animated: true)
    }

    private func performSwitch(_ account: OAAccount) {
        // 清掉上一个账号的上下文，避免「我的」里还显示旧用户
        OASession.shared.reset()
        let restored = AccountStore.shared.switchTo(accountID: account.id)
        guard restored else {
            goToLogin(account: account, message: "该账号的登录已过期，请重新登录")
            return
        }

        Task {
            await ProxyManager.shared.restartAfterSettingsChange()
            guard let base = ProxyManager.shared.baseURL else {
                await MainActor.run { self.goToLogin(account: account, message: "本地代理未就绪，请重试") }
                return
            }

            // 切换后必须校验会话是否真的有效，避免带着过期 Cookie 进入后满屏报错
            let probe = OAAPI(baseURL: base)
            if let context = try? await probe.fetchContext() {
                await MainActor.run {
                    CookieBridge.replaceAllInWebKit()
                    OASession.shared.configure(baseURL: base)
                    OASession.shared.update(context: context)
                    AppSettings.shared.hasSession = true
                    AppSettings.shared.username = account.username
                    RootCoordinator.shared.showWorkspace(baseURL: base, sessionID: "")
                }
            } else {
                await MainActor.run { self.goToLogin(account: account, message: "该账号的登录已失效，请重新登录") }
            }
        }
    }

    private func goToLogin(account: OAAccount, message: String) {
        AppSettings.shared.hasSession = false
        AppSettings.shared.username = account.username
        AppSettings.shared.server.host = account.host
        AppSettings.shared.server.port = account.port
        dismiss(animated: true) {
            RootCoordinator.shared.showLogin(message: message)
        }
    }
}

extension AccountListViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        accounts.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let account = accounts[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = account.displayName.isEmpty ? account.username : account.displayName
        content.secondaryText = [account.username, account.orgName, "\(account.host):\(account.port)"]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        content.secondaryTextProperties.color = Theme.textTertiary
        content.secondaryTextProperties.font = .systemFont(ofSize: 12)
        content.image = UIImage(systemName: "person.crop.circle")
        content.imageProperties.tintColor = Theme.brand
        cell.contentConfiguration = content
        if AccountStore.shared.currentID == account.id {
            cell.accessoryType = .checkmark
        } else {
            cell.accessoryType = .none
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let account = accounts[indexPath.row]
        guard AccountStore.shared.currentID != account.id else { return }
        switchAccount(account)
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        let account = accounts[indexPath.row]
        guard AccountStore.shared.currentID != account.id else {
            showAlert(title: "无法删除", message: "当前正在使用的账号不能删除")
            return
        }
        AccountStore.shared.remove(account.id)
        reload()
    }
}
