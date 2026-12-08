import UIKit

@MainActor
final class RootCoordinator {
    static let shared = RootCoordinator()

    private weak var window: UIWindow?

    func attach(window: UIWindow) {
        self.window = window
    }

    func makeRootViewController() -> UIViewController {
        return LoginViewController()
    }

    /// 登录成功后进入原生主界面
    func showWorkspace(baseURL: URL, sessionID: String) {
        let controller = AppTabBarController(baseURL: baseURL)
        setRoot(controller)
    }

    /// 网页兜底：完整门户（用于无法原生的功能）
    func showWorkspace(baseURL: URL, startURL: URL) {
        let controller = MainWebViewController(baseURL: baseURL, startURL: startURL)
        setRoot(controller)
    }

    func showLogin(message: String? = nil) {
        let controller = LoginViewController()
        controller.initialMessage = message
        setRoot(controller)
    }

    private func setRoot(_ controller: UIViewController) {
        guard let window else { return }
        UIView.transition(with: window, duration: 0.26, options: .transitionCrossDissolve) {
            window.rootViewController = controller
        }
    }
}
