import Foundation
import WebKit

/// 把 URLSession 登录得到的 Cookie 同步进 WKWebView，网页模式才能复用登录态
enum CookieBridge {
    static func syncToWebKit(completion: (() -> Void)? = nil) {
        let cookies = HTTPCookieStorage.shared.cookies ?? []
        let store = WKWebsiteDataStore.default().httpCookieStore
        let relevant = cookies.filter { cookie in
            let domain = cookie.domain.lowercased()
            return domain.contains("127.0.0.1") || domain.contains("localhost") || domain == "59.216.223.139"
        }
        guard !relevant.isEmpty else {
            completion?()
            return
        }
        let group = DispatchGroup()
        for cookie in relevant {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) {
            completion?()
        }
    }
}
