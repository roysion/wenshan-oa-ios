import UIKit
import WebKit

/// 网页兜底：完整门户（用于发文起草等无法原生的复杂表单）
final class WebFallbackViewController: UIViewController {
    private let startURL: URL
    private var webView: WKWebView!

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

        let close = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSelf))
        navigationItem.rightBarButtonItem = close

        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.websiteDataStore = .default()

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        CookieBridge.syncToWebKit { [weak self] in
            guard let self else { return }
            self.webView.load(URLRequest(url: self.startURL))
        }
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
