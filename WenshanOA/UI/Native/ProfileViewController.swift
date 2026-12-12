import UIKit

/// 我的：账号、连接方式、设置、退出
final class ProfileViewController: UIViewController {
    private let api: OAAPI
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let downloadOverlay = UIView()
    private let downloadBar = UIProgressView(progressViewStyle: .default)
    private let downloadLabel = UILabel()

    private struct Row {
        let title: String
        let detail: String?
        let symbol: String
        let action: () -> Void
    }

    private var sections: [(title: String, rows: [Row])] = []

    init(api: OAAPI) {
        self.api = api
        super.init(nibName: nil, bundle: nil)
        title = "我的"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true
        buildTable()
        buildDownloadOverlay()
        rebuildSections()
        NotificationCenter.default.addObserver(
            forName: .proxyStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.rebuildSections()
            self?.tableView.reloadData()
        }
    }

    private func buildDownloadOverlay() {
        downloadOverlay.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        downloadOverlay.isHidden = true
        downloadOverlay.translatesAutoresizingMaskIntoConstraints = false

        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false

        downloadLabel.font = Theme.caption(13)
        downloadLabel.textColor = Theme.textSecondary
        downloadLabel.text = "正在下载升级包…"
        downloadLabel.numberOfLines = 2

        downloadBar.progressTintColor = Theme.brand
        downloadBar.trackTintColor = Theme.separator
        downloadBar.translatesAutoresizingMaskIntoConstraints = false

        let cancel = SecondaryButton()
        cancel.setTitle("取消", for: .normal)
        cancel.addTarget(self, action: #selector(didTapCancelDownload), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [downloadLabel, downloadBar, cancel])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        stack.pinToEdges(of: card, insets: UIEdgeInsets(top: 16, left: 18, bottom: 12, right: 18))

        downloadOverlay.addSubview(card)
        view.addSubview(downloadOverlay)
        downloadOverlay.pinToEdges(of: view)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: downloadOverlay.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: downloadOverlay.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 260),
            downloadBar.heightAnchor.constraint(equalToConstant: 4),
        ])
    }

    @objc private func didTapCancelDownload() {
        UpdateDownloader.shared.cancel()
    }

    private func startUpdateDownload(_ release: Updater.Release) {
        guard let url = release.downloadURL else {
            showAlert(title: "下载失败", message: "该版本没有可用的安装包")
            return
        }
        downloadOverlay.isHidden = false
        downloadBar.progress = 0
        downloadLabel.text = "正在下载 \(release.tag)…"

        Task {
            do {
                let file = try await UpdateDownloader.shared.download(
                    from: url,
                    suggestedName: "WenshanOA-\(release.tag).ipa"
                ) { progress in
                    self.downloadBar.setProgress(Float(progress), animated: true)
                    self.downloadLabel.text = String(format: "正在下载 %@… %.0f%%", release.tag, progress * 100)
                }
                await MainActor.run {
                    self.downloadOverlay.isHidden = true
                    let alert = UIAlertController(
                        title: "下载完成",
                        message: "已下载 \(release.tag)\n文件：\(file.lastPathComponent)\n\n请用 Esign / 轻松签 打开该文件完成安装。",
                        preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "打开安装包", style: .default) { _ in
                        self.presentShareSheet(for: file)
                    })
                    alert.addAction(UIAlertAction(title: "稍后", style: .cancel))
                    self.present(alert, animated: true)
                }
            } catch {
                await MainActor.run {
                    self.downloadOverlay.isHidden = true
                    self.showAlert(
                        title: "下载失败",
                        message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    )
                }
            }
        }
    }

    private func presentShareSheet(for file: URL) {
        let activity = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(activity, animated: true)
    }

    private func buildTable() {
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.pinToEdges(of: view)
    }

    private func profileName() -> String {
        let context = OASession.shared.context
        if !context.userName.isEmpty {
            let org = context.displayOrgName
            return org.isEmpty ? context.userName : context.userName + " · " + org
        }
        return AppSettings.shared.username.isEmpty ? "—" : AppSettings.shared.username
    }

    private func rebuildSections() {
        let settings = AppSettings.shared
        let proxyState = ProxyManager.shared.state.displayText

        sections = [
            (
                "账号",
                [
                    Row(title: "当前用户", detail: profileName(), symbol: "person.crop.circle", action: {}),
                    Row(title: "OA 服务器", detail: settings.server.authority, symbol: "server.rack", action: {}),
                    Row(title: "机构码", detail: settings.server.unitCode, symbol: "building.2", action: {}),
                    Row(title: "账号管理", detail: "切换 / 添加账号", symbol: "person.2.badge.gearshape", action: { [weak self] in
                        let nav = UINavigationController(rootViewController: AccountListViewController())
                        self?.present(nav, animated: true)
                    }),
                ]
            ),
            (
                "连接",
                [
                    Row(
                        title: "内网访问方式",
                        detail: "\(settings.proxy.mode.title) · \(proxyState)",
                        symbol: "network",
                        action: { [weak self] in self?.openSettings() }
                    ),
                ]
            ),
            (
                "资料",
                [
                    Row(title: "最近浏览", detail: nil, symbol: "clock.arrow.circlepath", action: { [weak self] in
                        self?.navigationController?.pushViewController(ShelfViewController(mode: .recent), animated: true)
                    }),
                    Row(title: "我的星标", detail: nil, symbol: "star", action: { [weak self] in
                        self?.navigationController?.pushViewController(ShelfViewController(mode: .stars), animated: true)
                    }),
                ]
            ),
            (
                "关于",
                [
                    Row(title: "当前版本", detail: Updater.versionText, symbol: "info.circle", action: {}),
                    Row(title: "检查更新", detail: nil, symbol: "arrow.triangle.2.circlepath", action: { [weak self] in
                        self?.checkUpdate()
                    }),
                    Row(title: "清理缓存", detail: CacheCleaner.sizeText(), symbol: "trash", action: { [weak self] in
                        self?.confirmClearCache()
                    }),
                    Row(title: "诊断信息", detail: "账号 / 单位 / 服务器", symbol: "stethoscope", action: { [weak self] in
                        self?.navigationController?.pushViewController(DiagnosticsViewController(), animated: true)
                    }),
                ]
            ),
            (
                "更多",
                [
                    Row(
                        title: "完整功能（网页模式）",
                        detail: "发文起草等复杂表单",
                        symbol: "safari",
                        action: { [weak self] in self?.openWebFallback() }
                    ),
                    Row(
                        title: "退出登录",
                        detail: nil,
                        symbol: "rectangle.portrait.and.arrow.right",
                        action: { [weak self] in self?.confirmLogout() }
                    ),
                ]
            ),
        ]
    }

    private func checkUpdate() {
        let loading = UIAlertController(title: "检查更新", message: "正在获取最新版本…", preferredStyle: .alert)
        present(loading, animated: true)
        Task {
            do {
                let release = try await Updater.checkLatest()
                await MainActor.run {
                    loading.dismiss(animated: true) {
                        if Updater.isNewer(release) {
                            let alert = UIAlertController(
                                title: "发现新版本",
                                message: "最新：\(release.tag)\n当前：\(Updater.versionText)",
                                preferredStyle: .alert
                            )
                            if release.downloadURL != nil {
                                alert.addAction(UIAlertAction(title: "下载安装包", style: .default) { _ in
                                    self.startUpdateDownload(release)
                                })
                            }
                            alert.addAction(UIAlertAction(title: "稍后", style: .cancel))
                            self.present(alert, animated: true)
                        } else {
                            self.showAlert(title: "已是最新版本", message: "\(Updater.versionText)")
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    loading.dismiss(animated: true) {
                        self.showAlert(
                            title: "检查更新失败",
                            message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        )
                    }
                }
            }
        }
    }

    private func confirmClearCache() {
        let alert = UIAlertController(
            title: "清理缓存",
            message: "将清除网页缓存、临时下载文件，保留账号、密码与服务器设置。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "清理", style: .destructive) { [weak self] _ in
            Task {
                await CacheCleaner.clear()
                await MainActor.run {
                    self?.rebuildSections()
                    self?.tableView.reloadData()
                    self?.showAlert(title: "已清理", message: "缓存已释放")
                }
            }
        })
        present(alert, animated: true)
    }

    private func openSettings() {
        let controller = SettingsViewController()
        controller.onSaved = { [weak self] in
            self?.rebuildSections()
            self?.tableView.reloadData()
        }
        let nav = UINavigationController(rootViewController: controller)
        present(nav, animated: true)
    }

    private func openWebFallback() {
        guard let base = ProxyManager.shared.baseURL else {
            showAlert(title: "未连接", message: "本地代理尚未就绪，请先在设置中检查连接")
            return
        }
        let start = base.appendingPathComponent("/bsys/portal/indexAction")
        let web = WebFallbackViewController(startURL: start)
        let nav = UINavigationController(rootViewController: web)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    private func confirmLogout() {
        let alert = UIAlertController(title: "退出登录", message: "将清除本机会话，需要重新登录。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "退出", style: .destructive) { [weak self] _ in
            self?.performLogout()
        })
        present(alert, animated: true)
    }

    private func performLogout() {
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        AppSettings.shared.hasSession = false
        RootCoordinator.shared.showLogin()
    }
}

extension ProfileViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].title
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let row = sections[indexPath.section].rows[indexPath.row]

        var content = UIListContentConfiguration.valueCell()
        content.text = row.title
        content.secondaryText = row.detail
        content.secondaryTextProperties.color = Theme.textTertiary
        content.secondaryTextProperties.font = .systemFont(ofSize: 13)
        content.image = UIImage(systemName: row.symbol)
        content.imageProperties.tintColor = row.title == "退出登录" ? Theme.danger : Theme.brand
        cell.contentConfiguration = content
        cell.accessoryType = row.title == "退出登录" ? .none : .disclosureIndicator
        if row.title == "退出登录" {
            cell.textLabel?.textColor = Theme.danger
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        Haptics.tap()
        sections[indexPath.section].rows[indexPath.row].action()
    }
}
