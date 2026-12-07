import UIKit
import WebKit
import UserNotifications

final class MainWebViewController: UIViewController {
    private let baseURL: URL
    private let sessionID: String
    private let startURL: URL?

    private var webView: WKWebView!
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let toolbar = UIView()
    private var backButton: UIButton!
    private var forwardButton: UIButton!
    private var homeButton: UIButton!
    private var zoomButton: UIButton!
    private var moreButton: UIButton!
    private let refreshControl = UIRefreshControl()

    private let errorContainer = UIView()
    private let errorLabel = UILabel()

    private var progressObservation: NSKeyValueObservation?
    private var messageProxy: ScriptMessageProxy?
    private var badgeDot: UIView?

    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    private var webViewBottomConstraint: NSLayoutConstraint?

    // MARK: - 初始化

    init(baseURL: URL, sessionID: String) {
        self.baseURL = baseURL
        self.sessionID = sessionID
        self.startURL = nil
        DownloadsStorage.ensureDirectory()
        super.init(nibName: nil, bundle: nil)
    }

    init(baseURL: URL, startURL: URL) {
        self.baseURL = baseURL
        self.sessionID = ""
        self.startURL = startURL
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
        buildWebView()
        buildToolbar()
        buildProgress()
        buildErrorOverlay()
        loadPortalHome()
        requestBadgePermissionIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        badgeDot?.frame = CGRect(x: moreButton.bounds.maxX - 9, y: 2, width: 7, height: 7)
        badgeDot?.layer.cornerRadius = 3.5
    }

    // MARK: - 构建界面

    private func buildWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let controller = WKUserContentController()
        controller.addUserScript(MobileAdapter.makeUserScript())
        let proxy = ScriptMessageProxy(handler: self)
        controller.add(proxy, name: MobileAdapter.messageHandlerName)
        configuration.userContentController = controller
        messageProxy = proxy

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.pageZoom = CGFloat(AppSettings.shared.pageZoom)
        webView.scrollView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(didPullToRefresh), for: .valueChanged)

        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        webViewBottomConstraint = webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        webViewBottomConstraint?.isActive = true

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let progress = Float(webView.estimatedProgress)
                self.progressView.progress = progress
                self.progressView.isHidden = progress >= 0.999
            }
        }
    }

    private func buildToolbar() {
        toolbar.backgroundColor = Theme.card
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolbar)

        let separator = UIView()
        separator.backgroundColor = Theme.separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(separator)

        backButton = makeToolbarButton(symbol: "chevron.backward", action: #selector(didTapBack))
        forwardButton = makeToolbarButton(symbol: "chevron.forward", action: #selector(didTapForward))
        homeButton = makeToolbarButton(symbol: "house", action: #selector(didTapHome))
        zoomButton = makeToolbarButton(symbol: "textformat.size", action: #selector(didTapZoom))
        moreButton = makeToolbarButton(symbol: "ellipsis.circle", action: #selector(didTapMore))

        let stack = UIStackView(arrangedSubviews: [backButton, forwardButton, homeButton, zoomButton, moreButton])
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(stack)

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 46),

            separator.topAnchor.constraint(equalTo: toolbar.topAnchor),
            separator.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),

            stack.topAnchor.constraint(equalTo: toolbar.topAnchor),
            stack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -8),
            stack.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),
        ])

        // WebView 底部让出工具栏
        webViewBottomConstraint?.isActive = false
        webViewBottomConstraint = webView.bottomAnchor.constraint(equalTo: toolbar.topAnchor)
        webViewBottomConstraint?.isActive = true

        let dot = UIView()
        dot.backgroundColor = Theme.danger
        dot.isHidden = true
        moreButton.addSubview(dot)
        badgeDot = dot
        moreButton.clipsToBounds = false

        updateNavigationButtons()
    }

    private func makeToolbarButton(symbol: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)), for: .normal)
        button.tintColor = Theme.secondaryText
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func buildProgress() {
        progressView.progressTintColor = Theme.brand
        progressView.trackTintColor = .clear
        progressView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),
        ])
    }

    private func buildErrorOverlay() {
        errorContainer.backgroundColor = Theme.background
        errorContainer.isHidden = true
        errorContainer.translatesAutoresizingMaskIntoConstraints = false

        errorLabel.font = .systemFont(ofSize: 14)
        errorLabel.textColor = Theme.secondaryText
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center

        let retry = PrimaryButton()
        retry.setTitle("重试", for: .normal)
        retry.addTarget(self, action: #selector(didTapRetry), for: .touchUpInside)
        retry.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [errorLabel, retry])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        errorContainer.addSubview(stack)

        view.addSubview(errorContainer)

        NSLayoutConstraint.activate([
            errorContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            errorContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorContainer.bottomAnchor.constraint(equalTo: toolbar.topAnchor),

            stack.centerYAnchor.constraint(equalTo: errorContainer.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: errorContainer.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: errorContainer.trailingAnchor, constant: -32),
            retry.widthAnchor.constraint(equalToConstant: 140),
        ])
        stack.alignment = .center
    }

    // MARK: - 导航

    private func loadPortalHome() {
        if let startURL {
            load(url: startURL)
            return
        }
        let url = baseURL.appendingPathComponent("/bsys/portal/\(sessionID)/switch")
        load(url: url)
    }

    private func load(url: URL) {
        errorContainer.isHidden = true
        webView.load(URLRequest(url: url))
    }

    private func currentPortalHomeURL() -> URL {
        baseURL.appendingPathComponent("/bsys/portal/indexAction")
    }

    private func updateNavigationButtons() {
        backButton.isEnabled = webView.canGoBack
        forwardButton.isEnabled = webView.canGoForward
        backButton.alpha = webView.canGoBack ? 1 : 0.35
        forwardButton.alpha = webView.canGoForward ? 1 : 0.35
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

    // MARK: - 动作

    @objc private func didTapBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc private func didTapForward() {
        if webView.canGoForward { webView.goForward() }
    }

    @objc private func didTapHome() {
        load(url: currentPortalHomeURL())
    }

    @objc private func didTapRetry() {
        loadPortalHome()
    }

    @objc private func didPullToRefresh() {
        webView.reload()
        refreshControl.endRefreshing()
    }

    @objc private func didTapZoom() {
        let options: [(String, Double)] = [
            ("缩小到 70%", 0.7),
            ("缩小到 85%", 0.85),
            ("标准 100%", 1.0),
            ("放大到 115%", 1.15),
            ("放大到 130%", 1.30),
        ]
        let sheet = UIAlertController(title: "页面缩放", message: nil, preferredStyle: .actionSheet)
        for option in options {
            sheet.addAction(UIAlertAction(title: option.0, style: .default) { [weak self] _ in
                self?.applyZoom(option.1)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func applyZoom(_ value: Double) {
        webView.pageZoom = CGFloat(value)
        AppSettings.shared.pageZoom = value
    }

    @objc private func didTapMore() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "代理 / 服务器设置", style: .default) { [weak self] _ in
            self?.presentSettings()
        })
        sheet.addAction(UIAlertAction(title: "重新载入", style: .default) { [weak self] _ in
            self?.webView.reload()
        })
        sheet.addAction(UIAlertAction(title: "在浏览器中打开", style: .default) { [weak self] _ in
            guard let self else { return }
            let target = self.webView.url ?? self.currentPortalHomeURL()
            UIApplication.shared.open(target)
        })
        sheet.addAction(UIAlertAction(title: "退出登录", style: .destructive) { [weak self] _ in
            self?.didTapLogout()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(sheet)
    }

    private func presentSheet(_ sheet: UIAlertController) {
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = moreButton
            popover.sourceRect = moreButton.bounds
        }
        present(sheet, animated: true)
    }

    private func presentSettings() {
        let controller = SettingsViewController()
        controller.onSaved = { [weak self] in
            guard let self else { return }
            self.load(url: self.currentPortalHomeURL())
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

extension MainWebViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == MobileAdapter.messageHandlerName,
              let payload = message.body as? [String: Any],
              let type = payload["type"] as? String else { return }

        if type == "badge", let count = payload["count"] as? Int {
            setBadge(count)
        }
    }
}

extension MainWebViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.targetFrame == nil {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            decisionHandler(.cancel)
            return
        }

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
        updateNavigationButtons()
        refreshControl.endRefreshing()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleNavigationError(error)
    }

    private func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        showError("页面加载失败：\(error.localizedDescription)\n请检查代理设置或网络连接。")
    }

    private func isLoginURL(_ url: URL) -> Bool {
        let path = url.path.lowercased()
        return path.contains("login")
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
}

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
        let filename = suggestedFilename.isEmpty ? "download-\(arc4random())" : suggestedFilename
        let destination = directory.appendingPathComponent(filename)
        downloadDestinations[ObjectIdentifier(download)] = destination
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let destination = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        presentShareSheet(for: destination)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        showError("附件下载失败：\(error.localizedDescription)")
    }

    private func presentShareSheet(for url: URL) {
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = moreButton
            popover.sourceRect = moreButton.bounds
        }
        present(activity, animated: true)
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
