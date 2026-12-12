import UIKit
import WebKit

/// 网页兜底：强制以电脑版布局渲染（1920pt 宽的页面 + 外层可缩放移动）
final class WebFallbackViewController: UIViewController, UIScrollViewDelegate {
    private let startURL: URL

    private let outer = UIScrollView()
    private var webView: WKWebView!
    private var contentObserver: NSKeyValueObservation?
    private var userZoomed = false

    private let modeButton = UIButton(type: .system)
    private let zoomOutButton = UIButton(type: .system)
    private let zoomInButton = UIButton(type: .system)
    private let refreshButton = UIButton(type: .system)
    private let bottomBar = UIView()

    /// 电脑版渲染宽度（CSS px）
    private let desktopWidth: CGFloat = 1920
    private var isPCMode = true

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
        contentObserver?.invalidate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "完整功能"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSelf))
        buildScrollContainer()
        buildWebView()
        buildBottomBar()
        applyLayout()
        CookieBridge.syncToWebKit { [weak self] in
            guard let self else { return }
            self.webView.load(URLRequest(url: self.startURL))
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if abs(outer.bounds.width - lastLayoutWidth) > 0.5 {
            userZoomed = false
        }
        applyLayout()
    }

    // MARK: - 构建

    private func buildScrollContainer() {
        outer.delegate = self
        outer.bouncesZoom = true
        outer.alwaysBounceVertical = true
        outer.alwaysBounceHorizontal = true
        outer.showsVerticalScrollIndicator = true
        outer.showsHorizontalScrollIndicator = true
        outer.backgroundColor = Theme.background
        outer.translatesAutoresizingMaskIntoConstraints = false
        outer.contentInsetAdjustmentBehavior = .never
        view.addSubview(outer)
    }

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
        webView.allowsLinkPreview = true
        webView.customUserAgent = Self.desktopUserAgent
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        outer.addSubview(webView)

        contentObserver = webView.scrollView.observe(\.contentSize, options: [.new]) { [weak self] _, _ in
            // 纵向滚动由页面自己处理，这里不需要重排
            _ = self
        }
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

    // MARK: - 布局

    /// 电脑版：WebView 固定 1920 宽，外层滚动容器缩放显示；手机版：WebView 与应用同宽、自己滚动
    private var lastLayoutWidth: CGFloat = 0
    private var isAdjusting = false

    private func applyLayout(force: Bool = false) {
        let containerWidth = outer.bounds.width
        let containerHeight = outer.bounds.height
        // 布局尚未完成时不要设缩放，否则会缩成 0 变成白屏
        guard containerWidth > 50, containerHeight > 50 else { return }

        if isPCMode {
            let widthChanged = abs(containerWidth - lastLayoutWidth) > 0.5
            lastLayoutWidth = containerWidth

            let fitScale = max(0.05, containerWidth / desktopWidth)
            outer.minimumZoomScale = max(0.03, fitScale * 0.8)
            outer.maximumZoomScale = max(2.5, fitScale * 10)

            if force || widthChanged || !userZoomed {
                userZoomed = false
                outer.setZoomScale(fitScale, animated: false)
            }
            applyPCLayout(containerWidth: containerWidth, containerHeight: containerHeight)
        } else {
            lastLayoutWidth = containerWidth
            webView.scrollView.isScrollEnabled = true
            webView.frame = CGRect(x: 0, y: 0, width: containerWidth, height: containerHeight)
            outer.setZoomScale(1.0, animated: false)
            outer.contentSize = CGSize(width: containerWidth, height: containerHeight)
        }
    }

    /// 电脑版：WebView 固定 1920 宽，高度 = 可视高度 / 缩放比例；
    /// 外层只负责横向平移与缩放，纵向滚动仍交给页面自己
    private func applyPCLayout(containerWidth: CGFloat, containerHeight: CGFloat) {
        guard !isAdjusting else { return }
        isAdjusting = true
        defer { isAdjusting = false }

        let fitScale = max(0.05, containerWidth / desktopWidth)
        let scale = max(outer.zoomScale, max(0.03, fitScale * 0.8))
        let viewHeight = max(containerHeight / scale, containerHeight)
        webView.scrollView.isScrollEnabled = true
        webView.frame = CGRect(x: 0, y: 0, width: desktopWidth, height: viewHeight)
        outer.contentSize = CGSize(width: desktopWidth * scale, height: containerHeight)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        isPCMode ? webView : nil
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard isPCMode else { return }
        applyPCLayout(containerWidth: max(outer.bounds.width, 1), containerHeight: max(outer.bounds.height, 1))
    }

    // MARK: - 操作

    @objc private func toggleMode() {
        isPCMode.toggle()
        Haptics.tap()
        userZoomed = false
        webView.customUserAgent = isPCMode ? Self.desktopUserAgent : nil

        var configuration = modeButton.configuration
        configuration?.title = isPCMode ? "电脑版" : "手机版"
        configuration?.image = UIImage(
            systemName: isPCMode ? "desktopcomputer" : "iphone",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13)
        )
        configuration?.baseForegroundColor = isPCMode ? Theme.brand : Theme.textSecondary
        modeButton.configuration = configuration

        if isPCMode {
            outer.setZoomScale(1.0, animated: false)
        }
        applyLayout()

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
        webView.reload()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        userZoomed = true
    }

    @objc private func closeSelf() {
        dismiss(animated: true)
    }
}

extension WebFallbackViewController: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyLayout(force: true)
        // 空白检测：3 秒后如果页面几乎没有内容，给出提示
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.isPCMode else { return }
            webView.evaluateJavaScript("document.body ? document.body.innerText.trim().length : 0") { value, _ in
                let length = (value as? NSNumber)?.intValue ?? 0
                if length < 4 {
                    self.showBlankHint()
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showLoadError(error)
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


extension WebFallbackViewController {
    private func showBlankHint() {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(
            title: "页面显示为空",
            message: "电脑版布局下没取到内容，可以试试手机版，或重新加载。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "切到手机版", style: .default) { [weak self] _ in
            self?.toggleMode()
        })
        alert.addAction(UIAlertAction(title: "重新加载", style: .default) { [weak self] _ in
            self?.webView.reload()
        })
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
        present(alert, animated: true)
    }

    private func showLoadError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(
            title: "页面加载失败",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "重试", style: .default) { [weak self] _ in
            self?.webView.reload()
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }
}
