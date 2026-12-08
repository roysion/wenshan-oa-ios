import UIKit

enum Theme {
    /// 与 OA 顶栏一致的品牌蓝
    static let brand = UIColor(red: 0.016, green: 0.486, blue: 0.855, alpha: 1.0)      // #047CDA
    static let brandDeep = UIColor(red: 0.020, green: 0.353, blue: 0.647, alpha: 1.0)  // #055AA5
    static let background = UIColor(red: 0.953, green: 0.961, blue: 0.973, alpha: 1.0) // #F3F5F8
    static let card = UIColor.white
    static let fieldBackground = UIColor(red: 0.949, green: 0.957, blue: 0.969, alpha: 1.0)
    static let separated = UIColor(red: 0.898, green: 0.910, blue: 0.929, alpha: 1.0)
    static let text = UIColor(red: 0.106, green: 0.125, blue: 0.153, alpha: 1.0)
    static let textSecondary = UIColor(red: 0.420, green: 0.451, blue: 0.502, alpha: 1.0)
    static let textTertiary = UIColor(red: 0.612, green: 0.639, blue: 0.678, alpha: 1.0)
    static let separator = UIColor(red: 0.898, green: 0.910, blue: 0.929, alpha: 1.0)
    static let danger = UIColor(red: 0.851, green: 0.224, blue: 0.180, alpha: 1.0)
    static let success = UIColor(red: 0.133, green: 0.620, blue: 0.322, alpha: 1.0)
    static let warning = UIColor(red: 0.914, green: 0.588, blue: 0.078, alpha: 1.0)

    static let navHeight: CGFloat = 50
    static let stripHeight: CGFloat = 44
    static let corner: CGFloat = 12

    static func title(_ size: CGFloat = 17) -> UIFont { .systemFont(ofSize: size, weight: .semibold) }
    static func body(_ size: CGFloat = 15) -> UIFont { .systemFont(ofSize: size) }
    static func caption(_ size: CGFloat = 13) -> UIFont { .systemFont(ofSize: size) }
}

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

/// 深色阴影卡片
final class ShadowView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.card
        layer.cornerRadius = Theme.corner
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.06
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 细分割线
final class HairlineView: UIView {
    init(color: UIColor = Theme.separator) {
        super.init(frame: .zero)
        backgroundColor = color
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// SF Symbols 图标按钮
final class IconButton: UIButton {
    init(symbol: String, pointSize: CGFloat = 18, tint: UIColor = Theme.text) {
        super.init(frame: .zero)
        let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        setImage(UIImage(systemName: symbol, withConfiguration: configuration), for: .normal)
        tintColor = tint
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 44).isActive = true
        heightAnchor.constraint(equalToConstant: 44).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.4 : 1.0 }
    }
}

/// 带内边距的输入框
final class InsetTextField: UITextField {
    private let inset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        backgroundColor = Theme.fieldBackground
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        textColor = Theme.text
        font = .systemFont(ofSize: 16)
        tintColor = Theme.brand
        autocapitalizationType = .none
        autocorrectionType = .no
        clearButtonMode = .whileEditing
        heightAnchor.constraint(equalToConstant: 48).isActive = true
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
}

/// 主按钮
final class PrimaryButton: UIButton {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.brand
        setTitleColor(.white, for: .normal)
        titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        heightAnchor.constraint(equalToConstant: 50).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1.0 : 0.5 }
    }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? Theme.brandDeep : Theme.brand }
    }
}

/// 次要按钮（文字型）
final class SecondaryButton: UIButton {
    override init(frame: CGRect) {
        super.init(frame: frame)
        setTitleColor(Theme.brand, for: .normal)
        titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

extension UIView {
    func pinToEdges(of parent: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom),
        ])
    }
}

extension UIViewController {
    func showAlert(title: String, message: String, completion: (() -> Void)? = nil) {
        let controller = UIAlertController(title: title, message: message, preferredStyle: .alert)
        controller.addAction(UIAlertAction(title: "好", style: .default) { _ in completion?() })
        present(controller, animated: true)
    }
}
