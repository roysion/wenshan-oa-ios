import UIKit

/// 门户首页：原生卡片汇总各类待阅公文
final class HomeViewController: UIViewController {
    private let api: OAAPI
    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let refreshControl = UIRefreshControl()
    private let greetingLabel = UILabel()
    private let subLabel = UILabel()
    private let avatarLabel = UILabel()

    private var cards: [CategoryCardView] = []
    private var isLoading = false

    init(api: OAAPI) {
        self.api = api
        super.init(nibName: nil, bundle: nil)
        title = "门户"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.largeTitleDisplayMode = .always
        buildUI()
        updateGreetingName()
        OASession.shared.loadContextIfNeeded()
        load()
        NotificationCenter.default.addObserver(
            forName: .oaContextLoaded,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateGreetingName()
            self?.load()
        }
    }

    private func buildUI() {
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        refreshControl.tintColor = Theme.brand
        refreshControl.addTarget(self, action: #selector(load), for: .valueChanged)
        scrollView.refreshControl = refreshControl

        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
        ])

        buildHeader()
        for category in OADocCategory.allCases {
            let card = CategoryCardView(category: category)
            card.onMore = { [weak self] in
                guard let self else { return }
                let list = DocListViewController(source: HomeViewController.source(for: category))
                self.navigationController?.pushViewController(list, animated: true)
            }
            card.onSelect = { [weak self] item in
                guard let self else { return }
                let detail = DocDetailViewController(api: self.api, item: item)
                self.navigationController?.pushViewController(detail, animated: true)
            }
            cards.append(card)
            stack.addArrangedSubview(card)
        }
    }

    static func source(for category: OADocCategory) -> OAListSource {
        switch category {
        case .shangji: return .waitRecv(fenlei: "1")
        case .qita: return .waitRecv(fenlei: "2")
        case .huiyi: return .waitRecv(fenlei: "4")
        case .xinxi: return .waitRecv(fenlei: "3")
        case .neibu: return .innerWait
        case .shenpi: return .waitAuditDoc
        }
    }

    private func updateGreetingName() {
        let context = OASession.shared.context
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        let dateText = formatter.string(from: Date())

        var parts: [String] = [dateText]
        var org = context.displayOrgName
        if org.isEmpty {
            org = AccountStore.shared.currentAccount?.orgName ?? ""
        }
        if org.isEmpty {
            org = "未获取到单位信息"
        }
        parts.append(org)
        if !context.userName.isEmpty { parts.append(context.userName) }
        subLabel.text = parts.joined(separator: " · ")

        if !context.userName.isEmpty {
            avatarLabel.text = String(context.userName.prefix(1))
        }
    }

    private func buildHeader() {
        let hour = Calendar.current.component(.hour, from: Date())
        let greeting: String
        switch hour {
        case 5..<11: greeting = "早上好"
        case 11..<14: greeting = "中午好"
        case 14..<18: greeting = "下午好"
        default: greeting = "晚上好"
        }

        greetingLabel.text = greeting
        greetingLabel.font = .systemFont(ofSize: 22, weight: .bold)
        greetingLabel.textColor = Theme.text

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        subLabel.text = formatter.string(from: Date())
        subLabel.font = Theme.caption(12)
        subLabel.textColor = Theme.textTertiary

        avatarLabel.text = String(AppSettings.shared.username.prefix(1)).isEmpty ? "OA" : String(AppSettings.shared.username.prefix(1)).uppercased()
        avatarLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center
        avatarLabel.backgroundColor = Theme.brand
        avatarLabel.layer.cornerRadius = 21
        avatarLabel.layer.masksToBounds = true
        avatarLabel.translatesAutoresizingMaskIntoConstraints = false
        avatarLabel.widthAnchor.constraint(equalToConstant: 42).isActive = true
        avatarLabel.heightAnchor.constraint(equalToConstant: 42).isActive = true

        let textStack = UIStackView(arrangedSubviews: [greetingLabel, subLabel])
        textStack.axis = .vertical
        textStack.spacing = 3

        let row = UIStackView(arrangedSubviews: [textStack, UIView(), avatarLabel])
        row.axis = .horizontal
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView()
        container.addSubview(row)
        row.pinToEdges(of: container, insets: UIEdgeInsets(top: 4, left: 2, bottom: 8, right: 2))
        stack.addArrangedSubview(container)
    }

    @objc func load() {
        guard !isLoading else { return }
        isLoading = true
        cards.forEach { $0.setLoading() }
        let api = self.api
        Task {
            let context = OASession.shared.context
            var results: [OADocCategory: Result<[OADocItem], Error>] = [:]
            await withTaskGroup(of: (OADocCategory, Result<[OADocItem], Error>).self) { group in
                for category in OADocCategory.allCases {
                    group.addTask {
                        do {
                            let items = try await api.fetchDocuments(category: category, page: 1, rows: 99, context: context)
                            return (category, .success(items))
                        } catch {
                            return (category, .failure(error))
                        }
                    }
                }
                for await (category, result) in group {
                    results[category] = result
                }
            }
            await MainActor.run {
                for card in self.cards {
                    switch results[card.category] {
                    case .success(let items):
                        card.apply(items: items)
                    case .failure(let error):
                        card.applyError((error as? LocalizedError)?.errorDescription ?? "加载失败")
                    case .none:
                        card.apply(items: [])
                    }
                }
                self.isLoading = false
                self.refreshControl.endRefreshing()
            }
        }
    }
}

/// 门户上的一个分类卡片
final class CategoryCardView: UIView {
    let category: OADocCategory
    var onMore: (() -> Void)?
    var onSelect: ((OADocItem) -> Void)?

    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let rowsStack = UIStackView()
    private let iconView = UIImageView()
    private let statusLabel = UILabel()
    private var items: [OADocItem] = []

    init(category: OADocCategory) {
        self.category = category
        super.init(frame: .zero)
        backgroundColor = Theme.card
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
        buildUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildUI() {
        iconView.image = UIImage(systemName: category.symbol)
        iconView.tintColor = Theme.brand
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 20).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 20).isActive = true

        titleLabel.text = category.title
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = Theme.text

        countLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        countLabel.textColor = Theme.danger

        let moreButton = UIButton(type: .system)
        moreButton.setTitle("查看全部", for: .normal)
        moreButton.titleLabel?.font = .systemFont(ofSize: 12)
        moreButton.tintColor = Theme.brand
        moreButton.addTarget(self, action: #selector(didTapMore), for: .touchUpInside)

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = Theme.textTertiary
        chevron.contentMode = .scaleAspectFit
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.widthAnchor.constraint(equalToConstant: 12).isActive = true
        chevron.heightAnchor.constraint(equalToConstant: 12).isActive = true

        let header = UIStackView(arrangedSubviews: [iconView, titleLabel, countLabel, UIView(), moreButton, chevron])
        header.axis = .horizontal
        header.spacing = 6
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false

        rowsStack.axis = .vertical
        rowsStack.spacing = 0
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = Theme.caption(13)
        statusLabel.textColor = Theme.textTertiary
        statusLabel.text = "加载中…"
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(header)
        addSubview(rowsStack)
        addSubview(statusLabel)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            rowsStack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),

            statusLabel.topAnchor.constraint(equalTo: rowsStack.bottomAnchor, constant: 6),
            statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            statusLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
        ])
    }

    func setLoading() {
        statusLabel.text = "加载中…"
        statusLabel.isHidden = false
    }

    func apply(items newItems: [OADocItem]) {
        items = newItems
        if newItems.isEmpty {
            countLabel.text = ""
        } else if newItems.count >= 99 {
            countLabel.text = "99+"
        } else {
            countLabel.text = "\(newItems.count)"
        }
        rowsStack.arrangedSubviews.forEach {
            rowsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if newItems.isEmpty {
            statusLabel.text = "暂无待办"
            statusLabel.isHidden = false
            return
        }
        statusLabel.isHidden = true

        for (index, item) in newItems.prefix(3).enumerated() {
            let button = DocPreviewRow(item: item)
            button.onTap = { [weak self] in self?.onSelect?(item) }
            rowsStack.addArrangedSubview(button)
            if index < min(newItems.count, 3) - 1 {
                rowsStack.addArrangedSubview(HairlineView())
            }
        }
    }

    func applyError(_ message: String) {
        rowsStack.arrangedSubviews.forEach {
            rowsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        statusLabel.text = message
        statusLabel.isHidden = false
    }

    @objc private func didTapMore() {
        Haptics.tap()
        onMore?()
    }
}

/// 卡片里的一行公文预览
final class DocPreviewRow: UIControl {
    var onTap: (() -> Void)?
    private let titleLabel = UILabel()
    private let dateLabel = UILabel()

    init(item: OADocItem) {
        super.init(frame: .zero)
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = 3
        container.isUserInteractionEnabled = false
        container.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.text = item.title
        titleLabel.font = .systemFont(ofSize: 14)
        titleLabel.textColor = Theme.text
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail

        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        dateLabel.text = item.recvDate.map { formatter.string(from: $0) } ?? ""
        dateLabel.font = .systemFont(ofSize: 11)
        dateLabel.textColor = Theme.textTertiary

        container.addArrangedSubview(titleLabel)
        container.addArrangedSubview(dateLabel)
        addSubview(container)
        container.pinToEdges(of: self, insets: UIEdgeInsets(top: 9, left: 0, bottom: 9, right: 0))

        addTarget(self, action: #selector(didTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func didTap() {
        onTap?()
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1.0 }
    }
}
