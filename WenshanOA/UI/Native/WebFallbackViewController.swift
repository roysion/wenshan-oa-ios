import UIKit
import WebKit

/// 网页兜底：以「电脑版」方式打开门户（1920 宽布局 + 可缩放移动）
final class WebFallbackViewController: UIViewController {
    private let startURL: URL
    private var webView: WKWebView!

    private let modeButton = UIButton(type: .system)
    private let zoomOutButton = UIButton(type: .system)
    private let zoomInButton = UIButton(type: .system)
    private let refreshButton = UIButton(type: .system)
    private let bottomBar = UIView()

    private var isPCMode = true
    private var zoom: CGFloat = 1.0

    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    /// 强制 1920 宽的桌面版布局，并允许双指缩放
    private static let desktopViewportScript = """
    (function () {
      window.__oaPCMode = true;
      function apply() {
        if (window.__oaPCMode !== true) { return; }
        var content = 'width=1920, initial-scale=1, maximum-scale=5, user-scalable=yes';
        var meta = document.querySelector('meta[name=viewport]');
        if (!meta) {
          meta = document.createElement('meta');
          meta.setAttribute('name', 'viewport');
          (document.head || document.documentElement).appendChild(meta);
        }
        if (meta.getAttribute('content') !== content) {
          meta.setAttribute('content', content);
        }
        var style = document.getElementById('__oa_pc__');
        if (!style) {
          style = document.createElement('style');
          style.id = '__oa_pc__';
          style.appendChild(document.createTextNode('html{-webkit-text-size-adjust:100% !important}'));
          (document.head || document.documentElement).appendChild(style);
        }
      }
      apply();
      document.addEventListener('DOMContentLoaded', apply);
      setInterval(apply, 1200);
    })();
    """

    private static let mobileViewportScript = """
    (function () {
      var meta = document.querySelector('meta[name=viewport]');
      if (meta) { meta.setAttribute('content', 'width=device-width, initial-scale=1, maximum-scale=5, user-scalable=yes'); }
    })();
    """

    init(startURL: URL) {
        self.startURL = startURL
        super.init(nibName: nil, bundle: nil)
        title = "完整功能"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "完整功能"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSelf))
        buildWebView()
        buildBottomBar()
        applyMode(reload: false)
    }

    // MARK: - 界面

    private func buildWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.websiteDataStore = .default()

        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(
            source: Self.desktopViewportScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        configuration.userContentController = controller

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.scrollView.bouncesZoom = true
        webView.scrollView.maximumZoomScale = 5.0
        webView.scrollView.minimumZoomScale = 0.5
        webView.scrollView.pinchGestureRecognizer?.isEnabled = true
        webView.customUserAgent = Self.desktopUserAgent

        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private func buildBottomBar() {
        bottomBar.backgroundColor = Theme.card
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        let hairline = HairlineView()
        bottomBar.addSubview(hairline)

        configure(modeButton, title: "电脑版", symbol: "desktopcomputer")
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
            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 56),

            hairline.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor),
            hairline.topAnchor.constraint(equalTo: bottomBar.topAnchor),

            stack.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 6),
            stack.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -8),
            stack.heightAnchor.constraint(equalToConstant: 44),
        ])

        webView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor).isActive = true
    }

    private func configure(_ button: UIButton, title: String, symbol: String) {
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13))
        configuration.imagePadding = 5
        configuration.baseForegroundColor = Theme.textSecondary
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 12)
            return outgoing
        }
        button.configuration = configuration
    }

    // MARK: - 模式

    private func applyMode(reload: Bool) {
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
            webView.evaluateJavaScript(Self.desktopViewportScript, completionHandler: nil)
        } else {
            webView.evaluateJavaScript("window.__oaPCMode = false;", completionHandler: nil)
            webView.evaluateJavaScript(Self.mobileViewportScript, completionHandler: nil)
        }

        if reload {
            var request = URLRequest(url: webView.url ?? startURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            webView.load(request)
        } else {
            CookieBridge.syncToWebKit { [weak self] in
                guard let self else { return }
                self.webView.load(URLRequest(url: self.startURL))
            }
        }
    }

    @objc private func toggleMode() {
        isPCMode.toggle()
        Haptics.tap()
        applyMode(reload: true)
    }

    @objc private func zoomOut() {
        zoom = max(0.5, zoom - 0.15)
        webView.pageZoom = zoom
    }

    @objc private func zoomIn() {
        zoom = min(3.0, zoom + 0.15)
        webView.pageZoom = zoom
    }

    @objc private func refresh() {
        webView.reload()
    }

    @objc private func closeSelf() {
        dismiss(animated: true)
    }
}

extension WebFallbackViewController: WKNavigationDelegate, WKUIDelegate {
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
