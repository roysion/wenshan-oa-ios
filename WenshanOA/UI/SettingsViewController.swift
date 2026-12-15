import UIKit

final class SettingsViewController: UIViewController {
    var onSaved: (() -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    private let hostField = InsetTextField()
    private let portField = InsetTextField()
    private let unitCodeField = InsetTextField()

    private let modeControl = UISegmentedControl(items: ProxyMode.allCases.map { $0.title })
    private let modeDetailLabel = UILabel()
    private let dynamicStack = UIStackView()

    private let socksHostField = InsetTextField()
    private let socksPortField = InsetTextField()
    private let socksUserField = InsetTextField()
    private let socksPasswordField = InsetTextField()

    private let httpHostField = InsetTextField()
    private let httpPortField = InsetTextField()
    private let httpUserField = InsetTextField()
    private let httpPasswordField = InsetTextField()

    private let sshHostField = InsetTextField()
    private let sshPortField = InsetTextField()
    private let sshUserField = InsetTextField()
    private let sshPasswordField = InsetTextField()
    private let sshKeySwitch = UISwitch()
    private let sshKeyTextView = UITextView()

    private let autoUnitSwitch = UISwitch()
    private let autoUnitLabel = UILabel()
    private let unitCodeHint = UILabel()
    private let unitCodeFieldContainer = UIStackView()
    private let statusLabel = UILabel()
    private let testButton = SecondaryButton()
    private let saveButton = PrimaryButton()

    private var selectedMode: ProxyMode = .direct
    private var isTesting = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "设置"
        view.backgroundColor = Theme.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close,
            target: self,
            action: #selector(dismissSelf)
        )
        buildUI()
        configureCommonFields()
        loadValues()
    }

    private func buildUI() {
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
        ])

        stack.addArrangedSubview(sectionTitle("OA 服务器"))
        stack.addArrangedSubview(fieldRow(title: "服务器地址", field: hostField, placeholder: "59.216.223.139", keyboard: .URL))
        stack.addArrangedSubview(fieldRow(title: "端口", field: portField, placeholder: "7063", keyboard: .numberPad))
        buildUnitCodeSection()

        stack.setCustomSpacing(24, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(sectionTitle("内网访问方式"))
        stack.addArrangedSubview(modeControl)
        stack.addArrangedSubview(modeDetailLabel)

        modeControl.selectedSegmentIndex = ProxyMode.allCases.firstIndex(of: AppSettings.shared.proxy.mode) ?? 0
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        modeControl.selectedSegmentTintColor = Theme.brand

        modeDetailLabel.font = .systemFont(ofSize: 12)
        modeDetailLabel.textColor = Theme.textSecondary
        modeDetailLabel.numberOfLines = 0

        dynamicStack.axis = .vertical
        dynamicStack.spacing = 12
        stack.addArrangedSubview(dynamicStack)

        stack.setCustomSpacing(24, after: dynamicStack)
        stack.addArrangedSubview(statusLabel)
        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = Theme.textSecondary
        statusLabel.numberOfLines = 0

        testButton.setTitle("测试连接", for: .normal)
        testButton.contentHorizontalAlignment = .left
        testButton.addTarget(self, action: #selector(didTapTest), for: .touchUpInside)

        saveButton.setTitle("保存并应用", for: .normal)
        saveButton.addTarget(self, action: #selector(didTapSave), for: .touchUpInside)

        stack.addArrangedSubview(testButton)
        stack.addArrangedSubview(saveButton)
    }

    private func buildUnitCodeSection() {
        autoUnitSwitch.onTintColor = Theme.brand
        autoUnitSwitch.isOn = AppSettings.shared.autoUnitCode
        autoUnitSwitch.addTarget(self, action: #selector(toggleAutoUnit), for: .valueChanged)

        autoUnitLabel.text = "自动获取机构码"
        autoUnitLabel.font = .systemFont(ofSize: 15)
        autoUnitLabel.textColor = Theme.text

        let row = UIStackView(arrangedSubviews: [autoUnitLabel, UIView(), autoUnitSwitch])
        row.axis = .horizontal
        row.alignment = .center
        stack.addArrangedSubview(row)

        unitCodeHint.text = "登录时会从该服务器的登录页自动识别机构码，换单位部署也能直接登录。"
        unitCodeHint.font = .systemFont(ofSize: 12)
        unitCodeHint.textColor = Theme.textSecondary
        unitCodeHint.numberOfLines = 0
        stack.addArrangedSubview(unitCodeHint)

        unitCodeFieldContainer.axis = .vertical
        unitCodeFieldContainer.spacing = 6
        stack.addArrangedSubview(unitCodeFieldContainer)
        unitCodeFieldContainer.addArrangedSubview(fieldRow(title: "手动填写机构码", field: unitCodeField, placeholder: "例如 wszjyjoa", keyboard: .default))
        unitCodeFieldContainer.isHidden = AppSettings.shared.autoUnitCode
    }

    @objc private func toggleAutoUnit() {
        AppSettings.shared.autoUnitCode = autoUnitSwitch.isOn
        unitCodeFieldContainer.isHidden = autoUnitSwitch.isOn
    }

    private func sectionTitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = Theme.textSecondary
        return label
    }

    private func fieldRow(title: String, field: UITextField, placeholder: String, keyboard: UIKeyboardType) -> UIView {
        field.placeholder = placeholder
        field.keyboardType = keyboard
        field.autocapitalizationType = .none
        field.autocorrectionType = .no

        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 13)
        label.textColor = Theme.textSecondary

        let container = UIStackView(arrangedSubviews: [label, field])
        container.axis = .vertical
        container.spacing = 6
        return container
    }

    private func configureCommonFields() {
        for field in [socksPasswordField, httpPasswordField, sshPasswordField] {
            field.isSecureTextEntry = true
        }
        for field in [socksPortField, httpPortField, sshPortField, portField] {
            field.keyboardType = .numberPad
        }
        sshKeyTextView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        sshKeyTextView.backgroundColor = Theme.fieldBackground
        sshKeyTextView.layer.cornerRadius = 10
        sshKeyTextView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        sshKeyTextView.heightAnchor.constraint(equalToConstant: 120).isActive = true
        sshKeyTextView.autocapitalizationType = .none
        sshKeyTextView.autocorrectionType = .no
    }

    private func rebuildDynamicSection() {
        dynamicStack.arrangedSubviews.forEach {
            dynamicStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        selectedMode = ProxyMode.allCases[max(0, min(modeControl.selectedSegmentIndex, ProxyMode.allCases.count - 1))]
        modeDetailLabel.text = selectedMode.detail

        switch selectedMode {
        case .direct:
            let hint = UILabel()
            hint.text = "不加代理。仅当手机当前网络能直接访问 OA 地址时可用。"
            hint.font = .systemFont(ofSize: 13)
            hint.textColor = Theme.textSecondary
            hint.numberOfLines = 0
            dynamicStack.addArrangedSubview(hint)
        case .socks5:
            dynamicStack.addArrangedSubview(fieldRow(title: "代理地址", field: socksHostField, placeholder: "例如 192.168.1.10 或域名", keyboard: .URL))
            dynamicStack.addArrangedSubview(fieldRow(title: "端口", field: socksPortField, placeholder: "1080", keyboard: .numberPad))
            dynamicStack.addArrangedSubview(fieldRow(title: "用户名（可选）", field: socksUserField, placeholder: "留空表示无认证", keyboard: .default))
            dynamicStack.addArrangedSubview(fieldRow(title: "密码（可选）", field: socksPasswordField, placeholder: "留空表示无认证", keyboard: .default))
        case .http:
            dynamicStack.addArrangedSubview(fieldRow(title: "代理地址", field: httpHostField, placeholder: "例如 192.168.1.10", keyboard: .URL))
            dynamicStack.addArrangedSubview(fieldRow(title: "端口", field: httpPortField, placeholder: "8080", keyboard: .numberPad))
            dynamicStack.addArrangedSubview(fieldRow(title: "用户名（可选）", field: httpUserField, placeholder: "留空表示无认证", keyboard: .default))
            dynamicStack.addArrangedSubview(fieldRow(title: "密码（可选）", field: httpPasswordField, placeholder: "留空表示无认证", keyboard: .default))
        case .ssh:
            dynamicStack.addArrangedSubview(fieldRow(title: "跳板机地址", field: sshHostField, placeholder: "公网 IP 或域名", keyboard: .URL))
            dynamicStack.addArrangedSubview(fieldRow(title: "端口", field: sshPortField, placeholder: "22", keyboard: .numberPad))
            dynamicStack.addArrangedSubview(fieldRow(title: "用户名", field: sshUserField, placeholder: "登录跳板机的账号", keyboard: .default))

            let keyRow = UIStackView(arrangedSubviews: [label("使用私钥登录"), UIView(), sshKeySwitch])
            keyRow.axis = .horizontal
            keyRow.alignment = .center
            dynamicStack.addArrangedSubview(keyRow)
            sshKeySwitch.onTintColor = Theme.brand
            sshKeySwitch.addTarget(self, action: #selector(sshKeyToggled), for: .valueChanged)

            if sshKeySwitch.isOn {
                dynamicStack.addArrangedSubview(label("私钥（OpenSSH 格式 ed25519 / RSA，可留空表示不加密）"))
                dynamicStack.addArrangedSubview(sshKeyTextView)
            } else {
                dynamicStack.addArrangedSubview(fieldRow(title: "登录密码", field: sshPasswordField, placeholder: "跳板机登录密码", keyboard: .default))
            }
        }
    }

    private func label(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13)
        label.textColor = Theme.textSecondary
        label.numberOfLines = 0
        return label
    }

    private func loadValues() {
        let settings = AppSettings.shared
        let config = settings.proxy

        hostField.text = settings.server.host
        portField.text = String(settings.server.port)
        unitCodeField.text = settings.server.unitCode

        socksHostField.text = config.socksHost
        socksPortField.text = String(config.socksPort)
        socksUserField.text = config.socksUsername
        socksPasswordField.text = config.socksPassword

        httpHostField.text = config.httpHost
        httpPortField.text = String(config.httpPort)
        httpUserField.text = config.httpUsername
        httpPasswordField.text = config.httpPassword

        sshHostField.text = config.sshHost
        sshPortField.text = String(config.sshPort)
        sshUserField.text = config.sshUsername
        sshPasswordField.text = config.sshPassword
        sshKeySwitch.isOn = config.sshUsePrivateKey
        sshKeyTextView.text = config.sshPrivateKey

        rebuildDynamicSection()
        refreshStatus()
    }

    private func refreshStatus() {
        let state = ProxyManager.shared.state
        statusLabel.text = state.displayText
        switch state {
        case .running: statusLabel.textColor = Theme.success
        case .failed: statusLabel.textColor = Theme.danger
        default: statusLabel.textColor = Theme.textSecondary
        }
    }

    @objc private func modeChanged() {
        rebuildDynamicSection()
    }

    @objc private func sshKeyToggled() {
        rebuildDynamicSection()
    }

    @objc private func dismissSelf() {
        dismiss(animated: true)
    }

    private func collectConfiguration() -> (OAServerConfig, ProxyConfig)? {
        let host = (hostField.text ?? "").trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else {
            showAlert(title: "配置不完整", message: "请填写 OA 服务器地址")
            return nil
        }
        guard let port = Int((portField.text ?? "").trimmingCharacters(in: .whitespaces)), (1...65535).contains(port) else {
            showAlert(title: "配置不完整", message: "OA 服务器端口无效")
            return nil
        }
        let autoUnit = autoUnitSwitch.isOn
        let unitCode = (unitCodeField.text ?? "").trimmingCharacters(in: .whitespaces)
        if !autoUnit && unitCode.isEmpty {
            showAlert(title: "配置不完整", message: "请填写机构码，或打开「自动获取机构码」")
            return nil
        }

        var server = OAServerConfig()
        server.host = host
        server.port = port
        server.unitCode = autoUnit ? (unitCode.isEmpty ? AppSettings.shared.server.unitCode : unitCode) : unitCode

        // 从已有配置出发，保留所有模式的连接信息（切换模式不会丢）
        var config = AppSettings.shared.proxy
        config.mode = selectedMode

        // 先把界面上可见的各类字段写回（各模式字段都随界面加载过）
        let socksHost = (socksHostField.text ?? "").trimmingCharacters(in: .whitespaces)
        let socksPort = Int((socksPortField.text ?? "").trimmingCharacters(in: .whitespaces))
        let httpHost = (httpHostField.text ?? "").trimmingCharacters(in: .whitespaces)
        let httpPort = Int((httpPortField.text ?? "").trimmingCharacters(in: .whitespaces))
        let sshHost = (sshHostField.text ?? "").trimmingCharacters(in: .whitespaces)
        let sshPort = Int((sshPortField.text ?? "").trimmingCharacters(in: .whitespaces))

        if !socksHost.isEmpty { config.socksHost = socksHost }
        if let socksPort, (1...65535).contains(socksPort) { config.socksPort = socksPort }
        config.socksUsername = (socksUserField.text ?? "").trimmingCharacters(in: .whitespaces)
        config.socksPassword = socksPasswordField.text ?? ""

        if !httpHost.isEmpty { config.httpHost = httpHost }
        if let httpPort, (1...65535).contains(httpPort) { config.httpPort = httpPort }
        config.httpUsername = (httpUserField.text ?? "").trimmingCharacters(in: .whitespaces)
        config.httpPassword = httpPasswordField.text ?? ""

        if !sshHost.isEmpty { config.sshHost = sshHost }
        if let sshPort, (1...65535).contains(sshPort) { config.sshPort = sshPort }
        config.sshUsername = (sshUserField.text ?? "").trimmingCharacters(in: .whitespaces)
        config.sshUsePrivateKey = sshKeySwitch.isOn
        let privateKey = sshKeyTextView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !privateKey.isEmpty { config.sshPrivateKey = privateKey }
        let sshPassword = sshPasswordField.text ?? ""
        if !sshPassword.isEmpty { config.sshPassword = sshPassword }

        switch selectedMode {
        case .direct:
            break
        case .socks5:
            guard !config.socksHost.isEmpty, (1...65535).contains(config.socksPort) else {
                showAlert(title: "配置不完整", message: "请填写有效的 SOCKS5 地址和端口")
                return nil
            }
        case .http:
            guard !config.httpHost.isEmpty, (1...65535).contains(config.httpPort) else {
                showAlert(title: "配置不完整", message: "请填写有效的 HTTP 代理地址和端口")
                return nil
            }
        case .ssh:
            guard !config.sshHost.isEmpty, (1...65535).contains(config.sshPort), !config.sshUsername.isEmpty else {
                showAlert(title: "配置不完整", message: "请填写跳板机地址、端口和用户名")
                return nil
            }
            if config.sshUsePrivateKey {
                guard !privateKey.isEmpty else {
                    showAlert(title: "配置不完整", message: "请粘贴私钥内容")
                    return nil
                }
            } else {
                guard !sshPassword.isEmpty else {
                    showAlert(title: "配置不完整", message: "请填写跳板机登录密码")
                    return nil
                }
            }
        }

        return (server, config)
    }

    @objc private func didTapSave() {
        guard var (server, config) = collectConfiguration() else { return }
        let settings = AppSettings.shared
        let previous = settings.server
        if previous.host != server.host || previous.port != server.port {
            server.unitCode = AppSettings.shared.cachedUnitCode(host: server.host, port: server.port) ?? ""
        }
        settings.server = server
        settings.proxy = config
        AccountStore.shared.rebuildPasswordIndex()

        saveButton.isEnabled = false
        statusLabel.text = "正在应用配置…"
        Task {
            await ProxyManager.shared.restartAfterSettingsChange()
            saveButton.isEnabled = true
            refreshStatus()
            onSaved?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.dismiss(animated: true)
            }
        }
    }

    @objc private func didTapTest() {
        guard !isTesting else { return }
        guard var (server, config) = collectConfiguration() else { return }
        isTesting = true
        testButton.setTitle("正在测试…", for: .normal)
        statusLabel.text = "正在建立连接…"
        statusLabel.textColor = Theme.textSecondary

        let settings = AppSettings.shared
        let previous = settings.server
        if previous.host != server.host || previous.port != server.port {
            server.unitCode = AppSettings.shared.cachedUnitCode(host: server.host, port: server.port) ?? ""
        }
        settings.server = server
        settings.proxy = config

        Task {
            defer {
                isTesting = false
                testButton.setTitle("测试连接", for: .normal)
            }
            do {
                let started = Date()
                let base = try await ProxyManager.shared.start()
                var request = URLRequest(url: base.appendingPathComponent("/bsys/portal/login-jyj.html"))
                request.timeoutInterval = 20
                request.cachePolicy = .reloadIgnoringLocalCacheData
                let (_, response) = try await URLSession.shared.data(for: request)
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                if (200...399).contains(code) {
                    statusLabel.text = "连接成功（HTTP \(code)，耗时 \(elapsed) ms）"
                    statusLabel.textColor = Theme.success
                } else {
                    statusLabel.text = "已连上代理，但 OA 返回 HTTP \(code)"
                    statusLabel.textColor = Theme.warning
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                statusLabel.text = "连接失败：\(message)"
                statusLabel.textColor = Theme.danger
            }
        }
    }
}
