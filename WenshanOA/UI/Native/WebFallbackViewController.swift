import UIKit
import WebKit

/// 网页兜底：电脑版布局（WebView 固定 1920pt 宽，外层滚动容器缩放显示）
final class WebFallbackViewController: UIViewController, UIScrollViewDelegate {
    private let startURL: URL

    private let outer = UIScrollView()
    private var webView: WKWebView!
    private var progressObserver: NSKeyValueObservation?

    private let statusBar = UIView()
    private let statusLabel = UILabel()

    private let modeButton = UIButton(type: .system)
    private let zoomOutButton = UIButton(type: .system)
    private let zoomInButton = UIButton(type: .system)
    private let refreshButton = UIButton(type: .system)
    private let bottomBar = UIView()

    private let desktopWidth: CGFloat = 1920
    private let desktopHeight: CGFloat = 1080
    private var isPCMode = true
    private var appliedWidth: CGFloat = 0
    private var appliedHeight: CGFloat = 0
    private var isConfiguring = false
    private var userZoomed = false
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]

    /// 详情页里点击标题走的是 WPS 控件，iOS 无法执行；
    /// 这里在能拿到 fileId 时补一个「下载正文」按钮，走 OA 自己的下载接口
    private static let downloadHelperScript = """
    (function () {
      function findFileId() {
        try {
          if (window.mainData && typeof window.mainData.getValue === 'function') {
            var id = window.mainData.getValue('fileId');
            if (id) { return id; }
          }
        } catch (e) {}
        var anchors = document.querySelectorAll('a[href*="docDownloadAction"]');
        for (var i = 0; i < anchors.length; i++) {
          var m = (anchors[i].getAttribute('href') || '').match(/fileId=([^&]+)/);
          if (m) { return decodeURIComponent(m[1]); }
        }
        return null;
      }
      function attach() {
        var id = findFileId();
        if (!id) { return; }
        if (document.getElementById('__oa_dl__')) { return; }
        if (!document.body) { return; }
        var a = document.createElement('a');
        a.id = '__oa_dl__';
        a.textContent = '下载正文';
        a.href = '/bsys/document/docDownloadAction?fileId=' + encodeURIComponent(id);
        a.style.cssText = 'position:fixed;right:18px;bottom:90px;z-index:2147483000;' +
          'background:#047cda;color:#fff;padding:10px 16px;border-radius:20px;' +
          'font-size:15px;text-decoration:none;box-shadow:0 3px 10px rgba(0,0,0,.28)';
        document.body.appendChild(a);
      }
      attach();
      setInterval(attach, 1500);
    })();
    """

    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    init(startURL: URL) {
        self.startURL = startURL
        super.init(nibName: nil, bundle: nil)
        title = "完整功能"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        progressObserver?.invalidate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "完整功能"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSelf))
        buildWebView()
        buildStatusBar()
        buildBottomBar()
        setStatus("正在载入…")
        CookieBridge.syncToWebKit { [weak self] in
            guard let self else { return }
            self.webView.load(URLRequest(url: self.startURL))
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = outer.bounds.width
        let height = outer.bounds.height
        guard width > 50, height > 50 else { return }
        guard abs(width - appliedWidth) > 0.5 || abs(height - appliedHeight) > 0.5 else { return }
        appliedWidth = width
        appliedHeight = height
        configureLayout(width: width, height: height, resetZoom: true)
    }

    // MARK: - 构建

    private func buildWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.websiteDataStore = .default()

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(
            source: Self.downloadHelperScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        ))
        configuration.userContentController = controller

        webView.customUserAgent = Self.desktopUserAgent
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = true

        outer.delegate = self
        outer.bouncesZoom = true
        outer.alwaysBounceVertical = true
        outer.alwaysBounceHorizontal = true
        outer.showsVerticalScrollIndicator = true
        outer.showsHorizontalScrollIndicator = true
        outer.backgroundColor = Theme.background
        outer.contentInsetAdjustmentBehavior = .never
        outer.translatesAutoresizingMaskIntoConstraints = false
        outer.addSubview(webView)
        view.addSubview(outer)

        progressObserver = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            DispatchQueue.main.async {
                let progress = Int(webView.estimatedProgress * 100)
                if progress < 100 {
                    self?.setStatus("正在载入… \(progress)%")
                }
            }
        }
    }

    private func buildStatusBar() {
        statusBar.backgroundColor = Theme.text.withAlphaComponent(0.75)
        statusBar.layer.cornerRadius = 8
        statusBar.isHidden = true
        statusBar.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .white
        statusLabel.numberOfLines = 2
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        statusBar.addSubview(statusLabel)
        view.addSubview(statusBar)
        NSLayoutConstraint.activate([
            statusBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            statusBar.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
            statusLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 10),
            statusLabel.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -10),
            statusLabel.topAnchor.constraint(equalTo: statusBar.topAnchor, constant: 6),
            statusLabel.bottomAnchor.constraint(equalTo: statusBar.bottomAnchor, constant: -6),
        ])
    }

    private func buildBottomBar() {
        bottomBar.backgroundColor = Theme.card
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        let hairline = HairlineView()
        bottomBar.addSubview(hairline)

        configure(modeButton, title: isPCMode ? "电脑版" : "手机版", symbol: isPCMode ? "desktopcomputer" : "iphone", highlighted: isPCMode)
        configure(zoomOutButton, title: "缩小", symbol: "minus.magnifyingglass")
        configure(zoomInButton, title: "放大", symbol: "plus.magnifyingglass")
        configure(refreshButton, title: "刷新", symbol: "arrow.clockwise")

        modeButton.addTarget(self, action: #selector(toggleMode), for: .touchUpInside)
        zoomOutButton.addTarget(self, action: #selector(zoomOut), for: .touchUpInside)
        zoomInButton.addTarget(self, action: #selector(zoomIn), for: .touchUpInside)
        refreshButton.addTarget(self, action: #selector(refresh), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [modeButton, zoomOutButton, zoomInButton, refreshButton])
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(stack)

        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            outer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            outer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            outer.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 64),

            hairline.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor),
            hairline.topAnchor.constraint(equalTo: bottomBar.topAnchor),

            stack.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -8),
            stack.heightAnchor.constraint(equalToConstant: 40),
        ])
    }

    private func configure(_ button: UIButton, title: String, symbol: String, highlighted: Bool = false) {
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13))
        configuration.imagePadding = 5
        configuration.baseForegroundColor = highlighted ? Theme.brand : Theme.textSecondary
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 12)
            return outgoing
        }
        button.configuration = configuration
    }

    // MARK: - 布局（只在这里设一次缩放，绝不在布局回调里递归）

    private func configureLayout(width: CGFloat, height: CGFloat, resetZoom: Bool) {
        guard !isConfiguring, width > 50, height > 50 else { return }
        isConfiguring = true
        defer { isConfiguring = false }

        if isPCMode {
            // 给页面一个标准桌面视口 1920x1080，页面里的 JS 才能算对布局
            webView.frame = CGRect(x: 0, y: 0, width: desktopWidth, height: desktopHeight)

            let fit = max(0.05, min(width / desktopWidth, height / desktopHeight))
            outer.minimumZoomScale = max(0.03, fit * 0.8)
            outer.maximumZoomScale = max(3, fit * 12)
            if resetZoom || !userZoomed {
                userZoomed = false
                outer.zoomScale = fit
            }
            centerContent()
        } else {
            outer.minimumZoomScale = 1
            outer.maximumZoomScale = 1
            webView.frame = CGRect(x: 0, y: 0, width: width, height: height)
            outer.zoomScale = 1
            outer.contentSize = CGSize(width: width, height: height)
        }
    }

    /// 缩放后把画布居中
    private func centerContent() {
        let scaledWidth = desktopWidth * outer.zoomScale
        let scaledHeight = desktopHeight * outer.zoomScale
        outer.contentSize = CGSize(width: scaledWidth, height: scaledHeight)
        let insetX = max(0, (outer.bounds.width - scaledWidth) / 2)
        let insetY = max(0, (outer.bounds.height - scaledHeight) / 2)
        outer.contentInset = UIEdgeInsets(top: insetY, left: insetX, bottom: insetY, right: insetX)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        isPCMode ? webView : nil
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard isPCMode, !isConfiguring else { return }
        centerContent()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        userZoomed = true
    }

    // MARK: - 操作

    @objc private func toggleMode() {
        isPCMode.toggle()
        userZoomed = false
        Haptics.tap()
        webView.customUserAgent = isPCMode ? Self.desktopUserAgent : nil

        var configuration = modeButton.configuration
        configuration?.title = isPCMode ? "电脑版" : "手机版"
        configuration?.image = UIImage(
            systemName: isPCMode ? "desktopcomputer" : "iphone",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13)
        )
        configuration?.baseForegroundColor = isPCMode ? Theme.brand : Theme.textSecondary
        modeButton.configuration = configuration

        appliedWidth = 0
        appliedHeight = 0
        configureLayout(width: outer.bounds.width, height: outer.bounds.height, resetZoom: true)

        var request = URLRequest(url: webView.url ?? startURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        webView.load(request)
    }

    @objc private func zoomIn() {
        guard isPCMode else { return }
        userZoomed = true
        outer.setZoomScale(min(outer.zoomScale * 1.25, outer.maximumZoomScale), animated: true)
    }

    @objc private func zoomOut() {
        guard isPCMode else { return }
        userZoomed = true
        outer.setZoomScale(max(outer.zoomScale / 1.25, outer.minimumZoomScale), animated: true)
    }

    @objc private func refresh() {
        setStatus("正在载入…")
        webView.reload()
    }

    @objc private func closeSelf() {
        dismiss(animated: true)
    }

    private func setStatus(_ text: String, isError: Bool = false) {
        statusLabel.text = text
        statusBar.backgroundColor = (isError ? Theme.danger : Theme.text).withAlphaComponent(0.8)
        statusBar.isHidden = false
    }

    private func hideStatus(delay: TimeInterval = 1.2) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.statusBar.isHidden = true
        }
    }
}

extension WebFallbackViewController: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        let disposition = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        if !navigationResponse.canShowMIMEType || disposition.contains("attachment") {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        setStatus("正在载入…")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        setStatus("已载入")
        hideStatus()
        webView.evaluateJavaScript("document.body ? document.body.innerText.trim().length : 0") { [weak self] value, _ in
            let length = (value as? NSNumber)?.intValue ?? 0
            if length < 4 {
                self?.setStatus("页面内容为空（可切到手机版试试）", isError: true)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    private func report(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        setStatus("加载失败：\(error.localizedDescription)", isError: true)
    }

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
}


extension WebFallbackViewController: WKDownloadDelegate {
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
        let name = suggestedFilename.isEmpty
            ? "download-\(Int(Date().timeIntervalSince1970)).bin"
            : suggestedFilename
        var destination = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: destination.path) {
            let base = destination.deletingPathExtension().lastPathComponent
            let ext = destination.pathExtension
            let stamp = Int(Date().timeIntervalSince1970)
            destination = directory.appendingPathComponent(ext.isEmpty ? "\(base)-\(stamp)" : "\(base)-\(stamp).\(ext)")
        }
        downloadDestinations[ObjectIdentifier(download)] = destination
        setStatus("正在下载 \(name)…")
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        setStatus("下载完成")
        hideStatus()
        let activity = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(activity, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        setStatus("下载失败：\(error.localizedDescription)", isError: true)
    }
}
