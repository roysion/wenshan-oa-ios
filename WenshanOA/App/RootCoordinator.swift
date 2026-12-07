import UIKit

/// 应用根协调器：负责在「登录页」和「工作台(WebView)」之间切换。
final class RootCoordinator {
    static let shared = RootCoordinator()

    private init() {}

    func makeRootViewController() -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .white
        let label = UILabel()
        label.text = "文山OA"
        label.font = .systemFont(ofSize: 28, weight: .bold)
        label.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: vc.view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: vc.view.centerYAnchor),
        ])
        return vc
    }
}
