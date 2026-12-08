import UIKit

struct OAMenuItem: Codable {
    let id: String
    let name: String
    let top: String
    let group: String
    let icon: String?
    let url: String
    let activity: String?
}

/// 原生抽屉菜单：分组展示 OA 全部功能，支持搜索
final class DrawerViewController: UIViewController {
    var onSelect: ((OAMenuItem) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onLogout: (() -> Void)?

    private var allItems: [OAMenuItem] = []
    private var sections: [(title: String, items: [OAMenuItem])] = []

    private let dimView = UIView()
    private let panel = UIView()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let searchField = UITextField()
    private let nameLabel = UILabel()
    private let avatarLabel = UILabel()
    private let panelWidth: CGFloat

    private var isAnimatingIn = true

    init(userName: String) {
        panelWidth = min(320, UIScreen.main.bounds.width * 0.84)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        nameLabel.text = userName.isEmpty ? "已登录" : userName
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(items: [OAMenuItem]) {
        allItems = items
        applyFilter(searchField.text ?? "")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        buildDim()
        buildPanel()
    }

    private func buildDim() {
        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        dimView.alpha = 0
        dimView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dimView)
        dimView.pinToEdges(of: view)
        dimView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissSelf)))
    }

    private func buildPanel() {
        panel.backgroundColor = Theme.card
        panel.layer.cornerRadius = 20
        panel.layer.cornerCurve = .continuous
        panel.layer.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            panel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.widthAnchor.constraint(equalToConstant: panelWidth),
        ])

        // 头部：头像 + 姓名
        avatarLabel.text = String((nameLabel.text ?? "OA").prefix(1))
        avatarLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center
        avatarLabel.backgroundColor = Theme.brand
        avatarLabel.layer.cornerRadius = 20
        avatarLabel.layer.masksToBounds = true
        avatarLabel.translatesAutoresizingMaskIntoConstraints = false
        avatarLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true
        avatarLabel.heightAnchor.constraint(equalToConstant: 40).isActive = true

        nameLabel.font = Theme.title(16)
        nameLabel.textColor = Theme.text

        let subLabel = UILabel()
        subLabel.text = "文山州教育体育局协同办公"
        subLabel.font = Theme.caption(11)
        subLabel.textColor = Theme.textTertiary

        let nameStack = UIStackView(arrangedSubviews: [nameLabel, subLabel])
        nameStack.axis = .vertical
        nameStack.spacing = 2

        let header = UIStackView(arrangedSubviews: [avatarLabel, nameStack])
        header.axis = .horizontal
        header.spacing = 10
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(header)

        // 搜索框
        searchField.placeholder = "搜索功能"
        searchField.font = .systemFont(ofSize: 15)
        searchField.backgroundColor = Theme.fieldBackground
        searchField.layer.cornerRadius = 10
        searchField.layer.cornerCurve = .continuous
        searchField.clearButtonMode = .whileEditing
        searchField.autocorrectionType = .no
        searchField.autocapitalizationType = .none
        searchField.returnKeyType = .search
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let searchIcon = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        searchIcon.tintColor = Theme.textTertiary
        searchIcon.contentMode = .scaleAspectFit
        searchIcon.translatesAutoresizingMaskIntoConstraints = false
        searchField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 34, height: 36))
        searchField.leftViewMode = .always
        searchField.addSubview(searchIcon)

        panel.addSubview(searchField)
        searchField.heightAnchor.constraint(equalToConstant: 36).isActive = true

        // 列表
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.rowHeight = 56
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.keyboardDismissMode = .onDrag
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 12, right: 0)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(tableView)

        // 底部操作
        let footer = UIView()
        footer.backgroundColor = Theme.card
        footer.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(footer)

        let settingsButton = makeFooterButton(title: "设置", symbol: "gearshape", tint: Theme.text)
        settingsButton.addTarget(self, action: #selector(didTapSettings), for: .touchUpInside)
        let logoutButton = makeFooterButton(title: "退出登录", symbol: "rectangle.portrait.and.arrow.right", tint: Theme.danger)
        logoutButton.addTarget(self, action: #selector(didTapLogout), for: .touchUpInside)

        let footerStack = UIStackView(arrangedSubviews: [settingsButton, logoutButton])
        footerStack.axis = .horizontal
        footerStack.distribution = .fillEqually
        footerStack.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(footerStack)
        footerStack.pinToEdges(of: footer, insets: UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12))

        let footerLine = HairlineView()
        footer.addSubview(footerLine)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: panel.topAnchor, constant: 18),
            header.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 18),
            header.trailingAnchor.constraint(lessThanOrEqualTo: panel.trailingAnchor, constant: -12),

            searchField.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
            searchField.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            searchField.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),

            searchIcon.leadingAnchor.constraint(equalTo: searchField.leadingAnchor, constant: 12),
            searchIcon.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            searchIcon.widthAnchor.constraint(equalToConstant: 16),
            searchIcon.heightAnchor.constraint(equalToConstant: 16),

            footer.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 56),

            footerLine.topAnchor.constraint(equalTo: footer.topAnchor),
            footerLine.leadingAnchor.constraint(equalTo: footer.leadingAnchor),
            footerLine.trailingAnchor.constraint(equalTo: footer.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: footer.topAnchor),
        ])
    }

    private func makeFooterButton(title: String, symbol: String, tint: UIColor) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14))
        configuration.imagePadding = 6
        configuration.baseForegroundColor = tint
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 14, weight: .medium)
            return outgoing
        }
        button.configuration = configuration
        return button
    }

    // MARK: - 动画

    func present(from parent: UIViewController) {
        parent.present(self, animated: false) { [weak self] in
            self?.animateIn()
        }
    }

    private func animateIn() {
        panel.transform = CGAffineTransform(translationX: -panelWidth - 20, y: 0)
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.6) {
            self.dimView.alpha = 1
            self.panel.transform = .identity
        }
    }

    @objc private func dismissSelf() {
        let work = {
            self.dimView.alpha = 0
            self.panel.transform = CGAffineTransform(translationX: -self.panelWidth - 20, y: 0)
        }
        UIView.animate(withDuration: 0.24, animations: work) { _ in
            self.dismiss(animated: false)
        }
    }

    @objc private func didTapSettings() {
        dismissSelf()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.onOpenSettings?() }
    }

    @objc private func didTapLogout() {
        dismissSelf()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.onLogout?() }
    }

    // MARK: - 数据

    private func applyFilter(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = trimmed.isEmpty ? allItems : allItems.filter { item in
            item.name.localizedCaseInsensitiveContains(trimmed)
                || item.group.localizedCaseInsensitiveContains(trimmed)
                || item.top.localizedCaseInsensitiveContains(trimmed)
        }

        var order: [String] = []
        var bucket: [String: [OAMenuItem]] = [:]
        for item in matched {
            if bucket[item.top] == nil {
                bucket[item.top] = []
                order.append(item.top)
            }
            bucket[item.top]?.append(item)
        }
        sections = order.map { ($0, bucket[$0] ?? []) }
        tableView.reloadData()
    }
}

extension DrawerViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].items.count
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let container = UIView()
        let label = UILabel()
        label.text = sections[section].title
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = Theme.textTertiary
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])
        return container
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        30
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let item = sections[indexPath.section].items[indexPath.row]

        var content = UIListContentConfiguration.subtitleCell()
        content.text = item.name
        content.textProperties.font = .systemFont(ofSize: 15)
        content.textProperties.color = Theme.text
        content.secondaryText = item.group.isEmpty || item.group == item.top ? nil : item.group
        content.secondaryTextProperties.font = .systemFont(ofSize: 11)
        content.secondaryTextProperties.color = Theme.textTertiary
        content.image = UIImage(
            systemName: "circle.grid.2x2",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .light)
        )
        content.imageProperties.tintColor = Theme.brand.withAlphaComponent(0.7)
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        cell.selectionStyle = .default
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = sections[indexPath.section].items[indexPath.row]
        Haptics.tap()
        dismissSelf()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.onSelect?(item) }
    }
}

extension DrawerViewController: UITextFieldDelegate {
    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        let current = textField.text ?? ""
        let updated = (current as NSString).replacingCharacters(in: range, with: string)
        applyFilter(updated)
        return true
    }

    func textFieldShouldClear(_ textField: UITextField) -> Bool {
        applyFilter("")
        return true
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
