import UIKit

enum Theme {
    static let brand = UIColor(red: 0.043, green: 0.478, blue: 0.878, alpha: 1.0)
    static let brandDark = UIColor(red: 0.043, green: 0.267, blue: 0.545, alpha: 1.0)
    static let background = UIColor(red: 0.957, green: 0.969, blue: 0.980, alpha: 1.0)
    static let card = UIColor.white
    static let fieldBackground = UIColor(red: 0.957, green: 0.965, blue: 0.976, alpha: 1.0)
    static let text = UIColor(red: 0.110, green: 0.133, blue: 0.161, alpha: 1.0)
    static let secondaryText = UIColor(red: 0.420, green: 0.451, blue: 0.502, alpha: 1.0)
    static let separator = UIColor(red: 0.902, green: 0.914, blue: 0.933, alpha: 1.0)
    static let danger = UIColor(red: 0.851, green: 0.224, blue: 0.180, alpha: 1.0)
    static let success = UIColor(red: 0.133, green: 0.620, blue: 0.322, alpha: 1.0)
    static let warning = UIColor(red: 0.914, green: 0.588, blue: 0.078, alpha: 1.0)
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

    override func textRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: inset)
    }

    override func editingRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: inset)
    }

    override func placeholderRect(forBounds bounds: CGRect) -> CGRect {
        bounds.inset(by: inset)
    }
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
        didSet {
            alpha = isEnabled ? 1.0 : 0.55
        }
    }

    override var isHighlighted: Bool {
        didSet {
            backgroundColor = isHighlighted ? Theme.brandDark : Theme.brand
        }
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
