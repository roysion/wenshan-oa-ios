import UIKit

/// 顶部导航栏：左侧菜单、中间标题、右侧刷新/更多
final class NavBarView: UIView {
    let menuButton = IconButton(symbol: "line.3.horizontal")
    let refreshButton = IconButton(symbol: "arrow.clockwise")
    let moreButton = IconButton(symbol: "ellipsis.circle", pointSize: 19)
    private let titleLabel = UILabel()
    private let hairline = HairlineView()

    var title: String? {
        get { titleLabel.text }
        set {
            guard titleLabel.text != newValue else { return }
            titleLabel.text = newValue
            UIView.transition(with: titleLabel, duration: 0.18, options: .transitionCrossDissolve) {}
        }
    }

    init() {
        super.init(frame: .zero)
        backgroundColor = Theme.card
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = Theme.title(17)
        titleLabel.textColor = Theme.text
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(menuButton)
        addSubview(titleLabel)
        addSubview(refreshButton)
        addSubview(moreButton)
        addSubview(hairline)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Theme.navHeight),

            menuButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            menuButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            moreButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            moreButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -2),
            refreshButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: menuButton.trailingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: refreshButton.leadingAnchor, constant: -6),

            hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
