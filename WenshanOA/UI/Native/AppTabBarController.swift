import UIKit

/// 原生主界面：门户 / 公文 / 我的
final class AppTabBarController: UITabBarController {
    private let api: OAAPI

    init(baseURL: URL) {
        self.api = OAAPI(baseURL: baseURL)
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

        let documents = DocListViewController(api: api, category: .shangji)
        documents.tabBarItem = UITabBarItem(
            title: "公文",
            image: UIImage(systemName: "doc.text"),
            selectedImage: UIImage(systemName: "doc.text.fill")
        )

        let profile = ProfileViewController(api: api)
        profile.tabBarItem = UITabBarItem(
            title: "我的",
            image: UIImage(systemName: "person"),
            selectedImage: UIImage(systemName: "person.fill")
        )

        viewControllers = [
            UINavigationController(rootViewController: home),
            UINavigationController(rootViewController: documents),
            UINavigationController(rootViewController: profile),
        ]
        tabBar.tintColor = Theme.brand
    }
}
