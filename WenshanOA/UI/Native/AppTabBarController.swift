import UIKit

/// 原生主界面：门户 / 公文 / 我的
final class AppTabBarController: UITabBarController {
    private let api: OAAPI

    init(baseURL: URL) {
        self.api = OAAPI(baseURL: baseURL)
        OASession.shared.configure(baseURL: baseURL)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tabBar.isTranslucent = false
        tabBar.backgroundColor = Theme.card

        let home = HomeViewController(api: api)
        home.tabBarItem = UITabBarItem(
            title: "门户",
            image: UIImage(systemName: "house"),
            selectedImage: UIImage(systemName: "house.fill")
        )

        let receive = ReceiveDocMenuViewController()
        receive.tabBarItem = UITabBarItem(
            title: "收文管理",
            image: UIImage(systemName: "tray.full"),
            selectedImage: UIImage(systemName: "tray.full.fill")
        )

        let contacts = ContactsViewController()
        contacts.tabBarItem = UITabBarItem(
            title: "通讯录",
            image: UIImage(systemName: "person.2"),
            selectedImage: UIImage(systemName: "person.2.fill")
        )

        let profile = ProfileViewController(api: api)
        profile.tabBarItem = UITabBarItem(
            title: "我的",
            image: UIImage(systemName: "person"),
            selectedImage: UIImage(systemName: "person.fill")
        )

        NotificationCenter.default.addObserver(
            forName: .oaContextLoaded,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.startAlertsIfReady()
        }

        viewControllers = [
            UINavigationController(rootViewController: home),
            UINavigationController(rootViewController: receive),
            UINavigationController(rootViewController: contacts),
            UINavigationController(rootViewController: profile),
        ]
        tabBar.tintColor = Theme.brand
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        OASession.shared.loadContextIfNeeded()
        startAlertsIfReady()
    }

    private func startAlertsIfReady() {
        guard OASession.shared.contextLoaded, let api = OASession.shared.api else { return }
        OAAlertCenter.shared.start(api: api, context: OASession.shared.context)
    }
}
