import Foundation
import WebKit

/// 把 URLSession 登录得到的 Cookie 同步进 WKWebView，网页模式才能复用登录态
enum CookieBridge {
    /// 清空 WKWebView 的 Cookie 并重新同步（切换账号时用）
    static func replaceAllInWebKit(completion: (() -> Void)? = nil) {
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            let group = DispatchGroup()
            for cookie in cookies {
                group.enter()
                store.delete(cookie) { group.leave() }
            }
            group.notify(queue: .main) {
                syncToWebKit(completion: completion)
            }
        }
    }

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
