import UIKit

protocol TabStripViewDelegate: AnyObject {
    func tabStrip(_ strip: TabStripView, didSelect id: String)
    func tabStrip(_ strip: TabStripView, didClose id: String)
}

/// 原生标签条：替代 OA 网页里的标签栏
final class TabStripView: UIView {
    struct Tab {
        let id: String
        let title: String
        let active: Bool
        let closable: Bool
    }

    weak var delegate: TabStripViewDelegate?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let hairline = HairlineView()
    private var buttons: [UIButton] = []
    private var tabs: [Tab] = []

    init() {
        super.init(frame: .zero)
        backgroundColor = Theme.background
        translatesAutoresizingMaskIntoConstraints = false

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        addSubview(hairline)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Theme.stripHeight),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: 32),

            hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(tabs newTabs: [Tab]) {
        let sameShape = newTabs.count == tabs.count
            && zip(newTabs, tabs).allSatisfy { $0.id == $1.id && $0.title == $1.title && $0.active == $1.active }
        tabs = newTabs
        guard !sameShape else { return }

        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll()

        for tab in newTabs {
            let button = makeChip(tab)
            stack.addArrangedSubview(button)
            buttons.append(button)
        }

        layoutIfNeeded()
        scrollToActive(animated: true)
    }

    private func makeChip(_ tab: Tab) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.title = tab.title.isEmpty ? "未命名" : tab.title
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
        configuration.background.cornerRadius = 16
        configuration.background.backgroundColor = tab.active ? .white : .clear
        configuration.baseForegroundColor = tab.active ? Theme.brand : Theme.textSecondary
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 13, weight: tab.active ? .semibold : .regular)
            return outgoing
        }

        let button = UIButton(configuration: configuration)
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: 32).isActive = true
        button.tag = buttons.count
        button.addTarget(self, action: #selector(didTapChip(_:)), for: .touchUpInside)

        if tab.active {
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0.08
            button.layer.shadowRadius = 6
            button.layer.shadowOffset = CGSize(width: 0, height: 2)
        }

        if tab.closable {
            let interaction = UIContextMenuInteraction(delegate: self)
            button.addInteraction(interaction)
        }
        return button
    }

    @objc private func didTapChip(_ sender: UIButton) {
        guard sender.tag < tabs.count else { return }
        Haptics.select()
        delegate?.tabStrip(self, didSelect: tabs[sender.tag].id)
    }

    private func scrollToActive(animated: Bool) {
        guard let index = tabs.firstIndex(where: { $0.active }), index < buttons.count else { return }
        let button = buttons[index]
        let target = button.frame.insetBy(dx: -16, dy: 0)
        scrollView.scrollRectToVisible(target, animated: animated)
    }

    private func close(tabID: String) {
        delegate?.tabStrip(self, didClose: tabID)
    }
}

extension TabStripView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let button = interaction.view as? UIButton, button.tag < tabs.count else { return nil }
        let tab = tabs[button.tag]
        guard tab.closable else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let close = UIAction(title: "关闭标签", image: UIImage(systemName: "xmark"), attributes: .destructive) { _ in
                self?.close(tabID: tab.id)
            }
            return UIMenu(title: tab.title, children: [close])
        }
    }
}
