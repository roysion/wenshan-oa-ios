import UIKit
import WebKit
import UserNotifications

final class MainWebViewController: UIViewController {
    private let baseURL: URL
    private let startURL: URL
    private let sessionID: String
    private let fullWebMode: Bool

    private let navBar = NavBarView()
    private let tabStrip = TabStripView()
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private var webView: WKWebView!

    private let errorContainer = UIView()
    private let errorLabel = UILabel()

    private var progressObservation: NSKeyValueObservation?
    private var messageProxy: ScriptMessageProxy?
    private var badgeDot: UIView?

    private var menuItems: [OAMenuItem] = []
    private var tabs: [TabStripView.Tab] = []
    private var userName: String = ""
    private var didRequestMenus = false

    private var downloadDestinations: [ObjectIdentifier: URL] = [:]

    // MARK: - 初始化

    init(baseURL: URL, sessionID: String) {
        self.baseURL = baseURL
        self.sessionID = sessionID
        self.startURL = baseURL.appendingPathComponent("/bsys/portal/\(sessionID)/switch")
        self.fullWebMode = false
        DownloadsStorage.ensureDirectory()
        super.init(nibName: nil, bundle: nil)
    }

    init(baseURL: URL, startURL: URL, fullWebMode: Bool = false) {
        self.baseURL = baseURL
        self.sessionID = ""
        self.startURL = startURL
        self.fullWebMode = fullWebMode
        DownloadsStorage.ensureDirectory()
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        progressObservation?.invalidate()
    }

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        if fullWebMode {
            title = "完整功能"
            navigationController?.setNavigationBarHidden(false, animated: false)
        }
        buildChrome()
        buildWebView()
        buildErrorOverlay()
        if presentingViewController != nil {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                barButtonSystemItem: .close,
                target: self,
                action: #selector(closeSelf)
            )
        }
        CookieBridge.syncToWebKit { [weak self] in
            self?.loadPortal()
        }
        requestBadgePermissionIfNeeded()
    }

    // MARK: - 界面

    private func buildChrome() {
        navBar.menuButton.addTarget(self, action: #selector(didTapMenu), for: .touchUpInside)
        navBar.refreshButton.addTarget(self, action: #selector(didTapRefresh), for: .touchUpInside)
        navBar.moreButton.addTarget(self, action: #selector(didTapMore), for: .touchUpInside)

        tabStrip.delegate = self

        view.addSubview(navBar)
        view.addSubview(tabStrip)
        view.addSubview(progressView)

        progressView.progressTintColor = Theme.brand
        progressView.trackTintColor = .clear
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.isHidden = true

        NSLayoutConstraint.activate([
            navBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            navBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tabStrip.topAnchor.constraint(equalTo: navBar.bottomAnchor),
            tabStrip.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabStrip.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            progressView.topAnchor.constraint(equalTo: navBar.bottomAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),
        ])
    }

    private func buildWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.websiteDataStore = .default()

        let controller = WKUserContentController()
        if !fullWebMode {
            controller.addUserScript(MobileAdapter.makeUserScript())
        }
        let proxy = ScriptMessageProxy(handler: self)
        controller.add(proxy, name: MobileAdapter.messageHandlerName)
        configuration.userContentController = controller
        messageProxy = proxy

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsLinkPreview = true
        webView.allowsBackForwardNavigationGestures = false
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = Theme.background
        webView.scrollView.backgroundColor = Theme.background
        view.insertSubview(webView, belowSubview: navBar)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let progress = Float(webView.estimatedProgress)
                self.progressView.progress = progress
                self.progressView.isHidden = progress >= 0.999
            }
        }
    }

    private func buildErrorOverlay() {
        errorContainer.backgroundColor = Theme.background
        errorContainer.isHidden = true
        errorContainer.translatesAutoresizingMaskIntoConstraints = false

        errorLabel.font = .systemFont(ofSize: 14)
        errorLabel.textColor = Theme.textSecondary
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center

        let retry = PrimaryButton()
        retry.setTitle("重新加载", for: .normal)
        retry.addTarget(self, action: #selector(didTapRetry), for: .touchUpInside)
        retry.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [errorLabel, retry])
        stack.axis = .vertical
        stack.spacing = 20
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        errorContainer.addSubview(stack)
        view.addSubview(errorContainer)

        NSLayoutConstraint.activate([
            errorContainer.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            errorContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            stack.centerYAnchor.constraint(equalTo: errorContainer.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: errorContainer.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: errorContainer.trailingAnchor, constant: -32),
            retry.widthAnchor.constraint(equalToConstant: 160),
        ])
    }

    // MARK: - 导航

    private func loadPortal() {
        errorContainer.isHidden = true
        webView.load(URLRequest(url: startURL))
    }

    private func showError(_ message: String) {
        errorLabel.text = message
        errorContainer.isHidden = false
    }

    private func requestBadgePermissionIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.badge]) { _, _ in }
    }

    private func setBadge(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(max(0, count)) { _ in }
        badgeDot?.isHidden = count <= 0
    }

    // MARK: - 原生 → 网页

    private func callJS(_ script: String) {
        webView.evaluateJavaScript(script) { _, error in
            if error != nil {
                // 页面切换瞬间可能还没注入好，静默重试一次
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self.webView.evaluateJavaScript(script, completionHandler: nil)
                }
            }
        }
    }

    private func requestMenus() {
        webView.evaluateJavaScript("window.__oaNative ? window.__oaNative.menus() : null") { [weak self] result, _ in
            guard let self, let json = result as? String, let data = json.data(using: .utf8) else { return }
            guard let items = try? JSONDecoder().decode([OAMenuItem].self, from: data) else { return }
            self.didRequestMenus = true
            self.menuItems = items
        }
    }

    private func openMenu(_ item: OAMenuItem) {
        Haptics.tap()
        let escaped = item.id.replacingOccurrences(of: "'", with: "\\'")
        callJS("window.__oaNative && window.__oaNative.openMenu('\(escaped)')")
    }

    // MARK: - 动作

    @objc private func didTapMenu() {
        Haptics.tap()
        let drawer = DrawerViewController(userName: userName)
        drawer.update(items: menuItems)
        drawer.onSelect = { [weak self] item in
            self?.openMenu(item)
        }
        drawer.onOpenSettings = { [weak self] in
            self?.presentSettings()
        }
        drawer.onLogout = { [weak self] in
            self?.didTapLogout()
        }
        if menuItems.isEmpty {
            requestMenus()
            webView.evaluateJavaScript("window.__oaNative ? window.__oaNative.menus() : null") { [weak drawer] result, _ in
                guard let drawer, let json = result as? String, let data = json.data(using: .utf8),
                      let items = try? JSONDecoder().decode([OAMenuItem].self, from: data) else { return }
                drawer.update(items: items)
            }
        }
        drawer.present(from: self)
    }

    @objc private func didTapRefresh() {
        Haptics.tap()
        callJS("""
        (function(){ var f = document.querySelector('#tab-content iframe');
          if (f && f.contentWindow) { f.contentWindow.location.reload(); return true; }
          location.reload(); return false; })()
        """)
    }

    @objc private func closeSelf() {
        dismiss(animated: true)
    }

    @objc private func didTapRetry() {
        loadPortal()
    }

    @objc private func didTapMore() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "刷新当前页面", style: .default) { [weak self] _ in
            self?.didTapRefresh()
        })
        sheet.addAction(UIAlertAction(title: "代理 / 服务器设置", style: .default) { [weak self] _ in
            self?.presentSettings()
        })
        sheet.addAction(UIAlertAction(title: "在浏览器中打开", style: .default) { [weak self] _ in
            guard let self else { return }
            UIApplication.shared.open(self.webView.url ?? self.startURL)
        })
        sheet.addAction(UIAlertAction(title: "退出登录", style: .destructive) { [weak self] _ in
            self?.didTapLogout()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = navBar.moreButton
            popover.sourceRect = navBar.moreButton.bounds
        }
        present(sheet, animated: true)
    }

    private func presentSettings() {
        let controller = SettingsViewController()
        controller.onSaved = { [weak self] in
            guard let self else { return }
            self.loadPortal()
        }
        let nav = UINavigationController(rootViewController: controller)
        present(nav, animated: true)
    }

    private func didTapLogout() {
        let confirm = UIAlertController(title: "退出登录", message: "将清除本机会话，需要重新登录。", preferredStyle: .alert)
        confirm.addAction(UIAlertAction(title: "取消", style: .cancel))
        confirm.addAction(UIAlertAction(title: "退出", style: .destructive) { [weak self] _ in
            self?.performLogout()
        })
        present(confirm, animated: true)
    }

    private func performLogout() {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { cookies in
            cookies.forEach { store.delete($0) }
            DispatchQueue.main.async {
                HTTPCookieStorage.shared.removeCookies(since: .distantPast)
                AppSettings.shared.hasSession = false
                RootCoordinator.shared.showLogin()
            }
        }
    }
}

// MARK: - 网页 → 原生

extension MainWebViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == MobileAdapter.messageHandlerName,
              let payload = message.body as? [String: Any],
              let type = payload["type"] as? String else { return }

        switch type {
        case "menus":
            if let json = payload["payload"] as? String,
               let data = json.data(using: .utf8),
               let items = try? JSONDecoder().decode([OAMenuItem].self, from: data) {
                menuItems = items
            }
        case "tabs":
            if let json = payload["payload"] as? String,
               let data = json.data(using: .utf8),
               let raw = try? JSONDecoder().decode([RawTab].self, from: data) {
                applyTabs(raw)
            }
        case "title":
            if let title = payload["title"] as? String, !title.isEmpty {
                navBar.title = title
            }
        case "badge":
            if let count = payload["count"] as? Int {
                setBadge(count)
            }
        case "user":
            if let name = payload["name"] as? String {
                userName = name
            }
        case "ready":
            if !didRequestMenus {
                requestMenus()
            }
        default:
            break
        }
    }

    private func applyTabs(_ raw: [RawTab]) {
        tabs = raw.map { TabStripView.Tab(id: $0.id, title: $0.title, active: $0.active, closable: $0.closable) }
        tabStrip.update(tabs: tabs)
        if let active = tabs.first(where: { $0.active }), !active.title.isEmpty {
            navBar.title = active.title
        }
        badgeDot?.isHidden = true
    }
}

struct RawTab: Codable {
    let id: String
    let title: String
    let active: Bool
    let closable: Bool
}

// MARK: - 标签条

extension MainWebViewController: TabStripViewDelegate {
    func tabStrip(_ strip: TabStripView, didSelect id: String) {
        let escaped = id.replacingOccurrences(of: "'", with: "\\'")
        callJS("window.__oaNative && window.__oaNative.showTab('\(escaped)')")
    }

    func tabStrip(_ strip: TabStripView, didClose id: String) {
        let escaped = id.replacingOccurrences(of: "'", with: "\\'")
        callJS("window.__oaNative && window.__oaNative.closeTab('\(escaped)')")
    }
}

// MARK: - 导航代理

extension MainWebViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url {
            if isLoginURL(url) {
                decisionHandler(.cancel)
                DispatchQueue.main.async {
                    AppSettings.shared.hasSession = false
                    RootCoordinator.shared.showLogin(message: "会话已失效，请重新登录")
                }
                return
            }
            if url.scheme == "tel" || url.scheme == "mailto" {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorContainer.isHidden = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if !didRequestMenus {
            requestMenus()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    private func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        showError("页面加载失败：\(error.localizedDescription)\n请检查代理设置或网络连接。")
    }

    private func isLoginURL(_ url: URL) -> Bool {
        url.path.lowercased().contains("login")
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
}

// MARK: - 弹窗 / 上传

extension MainWebViewController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, animated: true)
    }
}

// MARK: - 附件下载

extension MainWebViewController: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        DownloadsStorage.ensureDirectory()
        guard let directory = DownloadsStorage.directoryURL else {
            completionHandler(nil)
            return
        }
        let filename = suggestedFilename.isEmpty ? "attachment-\(Int(Date().timeIntervalSince1970))" : suggestedFilename
        let destination = directory.appendingPathComponent(filename)
        downloadDestinations[ObjectIdentifier(download)] = destination
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let destination = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let activity = UIActivityViewController(activityItems: [destination], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = navBar.moreButton
            popover.sourceRect = navBar.moreButton.bounds
        }
        present(activity, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        showError("附件下载失败：\(error.localizedDescription)")
    }
}

/// 弱引用包装，避免 WKUserContentController 强引用控制器造成循环
final class ScriptMessageProxy: NSObject, WKScriptMessageHandler {
    private weak var handler: WKScriptMessageHandler?

    init(handler: WKScriptMessageHandler) {
        self.handler = handler
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        handler?.userContentController(userContentController, didReceive: message)
    }
}
