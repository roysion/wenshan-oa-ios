import UIKit

/// 诊断信息：账号、服务器、上下文字段，便于定位「单位名不对」这类问题
final class DiagnosticsViewController: UIViewController {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var rows: [(String, String)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "诊断信息"
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "复制",
            style: .plain,
            target: self,
            action: #selector(copyAll)
        )
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.pinToEdges(of: view)
        reload()
        NotificationCenter.default.addObserver(
            forName: .oaContextLoaded,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
    }

    private func reload() {
        let settings = AppSettings.shared
        let context = OASession.shared.context
        let account = AccountStore.shared.currentAccount
        let proxy = ProxyManager.shared.state.displayText

        rows = [
            ("App 版本", Updater.versionText),
            ("当前账号", account.map { "\($0.displayName.isEmpty ? $0.username : $0.displayName)（\($0.username)）" } ?? "未登记"),
            ("账号所属单位", account?.orgName ?? "—"),
            ("服务器", "\(settings.server.host):\(settings.server.port)"),
            ("机构码", settings.server.unitCode.isEmpty ? "未识别" : settings.server.unitCode),
            ("本地代理", proxy),
            ("上下文已加载", OASession.shared.contextLoaded ? "是" : "否"),
            ("用户姓名", context.userName.isEmpty ? "—" : context.userName),
            ("用户 ID", context.personID.isEmpty ? "—" : context.personID),
            ("机构 ID", context.ognID.isEmpty ? "—" : context.ognID),
            ("机构名 currentOgnName", context.ognName.isEmpty ? "—" : context.ognName),
            ("部门名 currentDeptName", context.deptName.isEmpty ? "—" : context.deptName),
            ("机构全路径", context.orgName.isEmpty ? "—" : context.orgName),
            ("门户显示单位", context.displayOrgName.isEmpty ? "未获取" : context.displayOrgName),
            ("最近日志", OALog.recent(25)),
        ]
        tableView.reloadData()
    }

    @objc private func copyAll() {
        let text = rows.map { "\($0.0)：\($0.1)" }.joined(separator: "\n")
        UIPasteboard.general.string = text
        Haptics.success()
        showAlert(title: "已复制", message: "诊断信息已复制到剪贴板")
    }
}

extension DiagnosticsViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let item = rows[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = item.0
        content.textProperties.font = .systemFont(ofSize: 13)
        content.textProperties.color = Theme.textSecondary
        content.secondaryText = item.1
        content.secondaryTextProperties.font = .systemFont(ofSize: 14)
        content.secondaryTextProperties.color = Theme.text
        content.secondaryTextProperties.numberOfLines = 12
        cell.contentConfiguration = content
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        UIPasteboard.general.string = rows[indexPath.row].1
        Haptics.select()
    }
}
