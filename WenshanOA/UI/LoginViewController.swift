import UIKit
import LocalAuthentication

final class LoginViewController: UIViewController {
    var initialMessage: String?

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let logoImageView = UIImageView()
    private let subtitleLabel = UILabel()
    private let proxyStatusView = UIView()
    private let proxyDot = UIView()
    private let proxyStatusLabel = UILabel()
    private let proxyStatusButton = UIButton(type: .system)

    private let usernameField = InsetTextField()
    private let passwordField = InsetTextField()
    private let captchaField = InsetTextField()
    private let captchaImageView = UIImageView()
    private let captchaButton = UIButton(type: .custom)
    private let captchaRow = UIStackView()

    private var serverButton: SecondaryButton?
    private var detectedUnitCode: String = ""
    private let rememberSwitch = UISwitch()
    private let rememberLabel = UILabel()
    private let biometricButton = SecondaryButton()
    private let loginButton = PrimaryButton()
    private let messageLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var loginClient: OALoginClient?
    private var isBusy = false
    private var didStart = false
    private var needsCaptcha = true
    private var lastCaptchaError = false

    private var keyboardObservers: [NSObjectProtocol] = []

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        buildUI()
        restoreState()
        registerNotifications()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didStart {
            didStart = true
            Task { await prepareConnection() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        view.endEditing(true)
    }

    deinit {
        keyboardObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - 布局

    private func buildUI() {
        let settingsButton = UIButton(type: .system)
        settingsButton.setImage(UIImage(systemName: "gearshape"), for: .normal)
        settingsButton.tintColor = Theme.textSecondary
        settingsButton.addTarget(self, action: #selector(didTapSettings), for: .touchUpInside)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(settingsButton)

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            settingsButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            settingsButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            settingsButton.widthAnchor.constraint(equalToConstant: 40),
            settingsButton.heightAnchor.constraint(equalToConstant: 40),

            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 40),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -32),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 24),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -24),
        ])

        buildHeader()
        buildProxyStatus()
        buildFields()
        buildActions()
        buildMessage()
    }

    private func buildHeader() {
        logoImageView.image = UIImage(named: "BrandLogo")
        logoImageView.contentMode = .scaleAspectFit
        logoImageView.translatesAutoresizingMaskIntoConstraints = false
        logoImageView.heightAnchor.constraint(equalToConstant: 44).isActive = true

        subtitleLabel.text = "文山州教育和体育局协同办公平台"
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = Theme.textSecondary
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        let header = UIStackView(arrangedSubviews: [logoImageView, subtitleLabel])
        header.axis = .vertical
        header.spacing = 10
        header.alignment = .center
        contentStack.addArrangedSubview(header)
        contentStack.setCustomSpacing(24, after: header)
    }

    private func buildProxyStatus() {
        proxyStatusView.backgroundColor = Theme.card
        proxyStatusView.layer.cornerRadius = 12
        proxyStatusView.layer.cornerCurve = .continuous
        proxyStatusView.translatesAutoresizingMaskIntoConstraints = false

        proxyDot.backgroundColor = Theme.warning
        proxyDot.layer.cornerRadius = 4
        proxyDot.translatesAutoresizingMaskIntoConstraints = false
        proxyDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        proxyDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        proxyStatusLabel.text = "正在检查网络…"
        proxyStatusLabel.font = .systemFont(ofSize: 13)
        proxyStatusLabel.textColor = Theme.textSecondary
        proxyStatusLabel.numberOfLines = 2

        proxyStatusButton.setTitle("配置", for: .normal)
        proxyStatusButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        proxyStatusButton.addTarget(self, action: #selector(didTapSettings), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [proxyDot, proxyStatusLabel, proxyStatusButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        proxyStatusView.addSubview(row)
        row.pinToEdges(of: proxyStatusView, insets: UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12))

        contentStack.addArrangedSubview(proxyStatusView)
    }

    private func buildFields() {
        usernameField.placeholder = "用户名"
        usernameField.textContentType = .username
        usernameField.returnKeyType = .next
        usernameField.delegate = self
        usernameField.backgroundColor = .clear
        usernameField.clearButtonMode = .never
        usernameField.heightAnchor.constraint(equalToConstant: 52).isActive = true

        passwordField.placeholder = "密码"
        passwordField.isSecureTextEntry = true
        passwordField.textContentType = .password
        passwordField.returnKeyType = .next
        passwordField.delegate = self
        passwordField.backgroundColor = .clear
        passwordField.clearButtonMode = .never
        passwordField.heightAnchor.constraint(equalToConstant: 52).isActive = true

        captchaField.placeholder = "验证码"
        captchaField.autocapitalizationType = .none
        captchaField.returnKeyType = .go
        captchaField.delegate = self
        captchaField.backgroundColor = .clear
        captchaField.clearButtonMode = .never
        captchaField.heightAnchor.constraint(equalToConstant: 52).isActive = true

        captchaImageView.contentMode = .scaleAspectFit
        captchaImageView.layer.cornerRadius = 6
        captchaImageView.clipsToBounds = true
        captchaImageView.backgroundColor = Theme.fieldBackground

        captchaButton.addSubview(captchaImageView)
        captchaImageView.translatesAutoresizingMaskIntoConstraints = false
        captchaImageView.pinToEdges(of: captchaButton)
        captchaButton.layer.cornerRadius = 6
        captchaButton.clipsToBounds = true
        captchaButton.addTarget(self, action: #selector(didTapCaptcha), for: .touchUpInside)
        captchaButton.translatesAutoresizingMaskIntoConstraints = false
        captchaButton.widthAnchor.constraint(equalToConstant: 92).isActive = true
        captchaButton.heightAnchor.constraint(equalToConstant: 36).isActive = true

        captchaRow.axis = .horizontal
        captchaRow.spacing = 10
        captchaRow.alignment = .center
        captchaRow.addArrangedSubview(captchaField)
        captchaRow.addArrangedSubview(captchaButton)

        // 像 iOS 分组表单一样：一张卡片 + 细分隔线
        let card = ShadowView()
        card.layer.cornerRadius = 14
        card.translatesAutoresizingMaskIntoConstraints = false

        let rows = UIStackView(arrangedSubviews: [
            usernameField, HairlineView(), passwordField, HairlineView(), captchaRow,
        ])
        rows.axis = .vertical
        rows.spacing = 0
        rows.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(rows)
        rows.pinToEdges(of: card, insets: UIEdgeInsets(top: 4, left: 16, bottom: 4, right: 16))

        rememberLabel.text = "记住密码（Face ID 解锁）"
        rememberLabel.font = .systemFont(ofSize: 13)
        rememberLabel.textColor = Theme.textSecondary
        rememberSwitch.onTintColor = Theme.brand
        rememberSwitch.transform = CGAffineTransform(scaleX: 0.82, y: 0.82)

        let rememberRow = UIStackView(arrangedSubviews: [rememberLabel, UIView(), rememberSwitch])
        rememberRow.axis = .horizontal
        rememberRow.alignment = .center

        contentStack.addArrangedSubview(card)
        contentStack.setCustomSpacing(10, after: card)
        contentStack.addArrangedSubview(rememberRow)
    }

    private func buildActions() {
        loginButton.setTitle("登 录", for: .normal)
        loginButton.addTarget(self, action: #selector(didTapLogin), for: .touchUpInside)

        biometricButton.setTitle("使用 Face ID 填充账号密码", for: .normal)
        biometricButton.addTarget(self, action: #selector(didTapBiometrics), for: .touchUpInside)
        biometricButton.isHidden = true

        let serverButton = SecondaryButton()
        serverButton.titleLabel?.font = .systemFont(ofSize: 13)
        serverButton.addTarget(self, action: #selector(didTapSettings), for: .touchUpInside)
        self.serverButton = serverButton
        refreshServerLabel()

        contentStack.addArrangedSubview(loginButton)
        contentStack.addArrangedSubview(biometricButton)
        contentStack.addArrangedSubview(serverButton)
    }

    private func buildMessage() {
        messageLabel.font = .systemFont(ofSize: 13)
        messageLabel.textColor = Theme.danger
        messageLabel.numberOfLines = 0
        messageLabel.textAlignment = .center
        messageLabel.isHidden = true
        contentStack.addArrangedSubview(messageLabel)

        spinner.hidesWhenStopped = true
        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        loginButton.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: loginButton.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: loginButton.centerYAnchor),
        ])
    }

    // MARK: - 状态

    private func restoreState() {
        let settings = AppSettings.shared

        // 优先后台最后使用的账号 + 该账号保存的密码
        if let account = AccountStore.shared.currentAccount {
            usernameField.text = account.username
            if let password = AccountStore.shared.password(for: account), !password.isEmpty {
                passwordField.text = password
                rememberSwitch.isOn = true
            }
        } else {
            usernameField.text = settings.username
        }
        if settings.autoUnitCode == false { detectedUnitCode = settings.server.unitCode }
        rememberSwitch.isOn = settings.biometricsEnabled && !settings.savedPassword.isEmpty
        biometricButton.isHidden = settings.savedPassword.isEmpty

        if let message = initialMessage, !message.isEmpty {
            showMessage(message, color: Theme.warning)
        }
    }

    private func registerNotifications() {
        let proxyObserver = NotificationCenter.default.addObserver(
            forName: .proxyStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshProxyStatus()
        }
        keyboardObservers.append(proxyObserver)

        let keyboardShow = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let overlap = max(0, self.view.bounds.maxY - frame.minY)
            self.scrollView.contentInset.bottom = overlap
            self.scrollView.verticalScrollIndicatorInsets.bottom = overlap
        }
        keyboardObservers.append(keyboardShow)

        let keyboardHide = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scrollView.contentInset.bottom = 0
        }
        keyboardObservers.append(keyboardHide)
    }

    private func refreshServerLabel() {
        let server = AppSettings.shared.server
        let code = detectedUnitCode.isEmpty ? server.unitCode : detectedUnitCode
        let suffix = code.isEmpty ? "" : " · 机构码 \(code)"
        serverButton?.setTitle("服务器：\(server.authority)\(suffix)", for: .normal)
    }

    private func refreshProxyStatus() {
        let state = ProxyManager.shared.state
        proxyStatusLabel.text = state.displayText
        switch state {
        case .running:
            proxyDot.backgroundColor = Theme.success
        case .failed:
            proxyDot.backgroundColor = Theme.danger
        case .starting, .stopped:
            proxyDot.backgroundColor = Theme.warning
        }
    }

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        loginButton.isEnabled = !busy
        loginButton.setTitle(busy ? "" : "登 录", for: .normal)
        if busy {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
    }

    private func showMessage(_ text: String, color: UIColor = Theme.danger) {
        messageLabel.text = text
        messageLabel.textColor = color
        messageLabel.isHidden = text.isEmpty
    }

    // MARK: - 网络

    private func prepareConnection() async {
        refreshProxyStatus()
        do {
            let base = try await ProxyManager.shared.startIfNeeded()
            refreshProxyStatus()
            let client = OALoginClient(baseURL: base)
            loginClient = client

            // 上次登录过：直接用已持久化的 Cookie 进工作台，会话失效会自动退回登录页
            if AppSettings.shared.hasSession {
                let probe = OAAPI(baseURL: base)
                if (try? await probe.fetchContext()) != nil {
                    OASession.shared.configure(baseURL: base)
                    RootCoordinator.shared.showWorkspace(baseURL: base, sessionID: "")
                    return
                }
                AppSettings.shared.hasSession = false
                showMessage("上次的登录已过期，请重新登录")
            }

            if AppSettings.shared.autoUnitCode,
               let detected = try? await client.fetchUnitCode(),
               !detected.isEmpty {
                detectedUnitCode = detected
                AppSettings.shared.server.unitCode = detected
                refreshServerLabel()
            }
            let settings = try await client.fetchSettings()
            needsCaptcha = settings.needsCaptcha
            captchaRow.isHidden = !needsCaptcha
            if needsCaptcha {
                await loadCaptcha()
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            showMessage(message)
            refreshProxyStatus()
        }
    }

    private func loadCaptcha() async {
        guard let client = loginClient else { return }
        captchaImageView.alpha = 0.4
        defer { captchaImageView.alpha = 1.0 }
        do {
            let data = try await client.fetchCaptchaImage()
            if let image = UIImage(data: data) {
                captchaImageView.image = image
            }
            captchaField.text = ""
        } catch {
            showMessage((error as? LocalizedError)?.errorDescription ?? "验证码加载失败")
        }
    }

    // MARK: - 操作

    @objc private func didTapCaptcha() {
        Task { await loadCaptcha() }
    }

    @objc private func didTapSettings() {
        let controller = SettingsViewController()
        controller.onSaved = { [weak self] in
            guard let self else { return }
            Task {
                await ProxyManager.shared.restartAfterSettingsChange()
                await self.prepareConnection()
            }
        }
        let nav = UINavigationController(rootViewController: controller)
        present(nav, animated: true)
    }

    @objc private func didTapBiometrics() {
        let settings = AppSettings.shared
        let saved = settings.savedPassword
        guard !saved.isEmpty else {
            showMessage("未保存密码，请先手动登录一次并打开“记住密码”")
            return
        }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            showMessage("当前设备不支持生物识别或未设置密码")
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁已保存的 OA 账号密码") { [weak self] success, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if success {
                    self.usernameField.text = settings.username
                    self.passwordField.text = saved
                    self.showMessage("")
                } else {
                    self.showMessage("身份验证未通过")
                }
            }
        }
    }

    @objc private func didTapLogin() {
        guard !isBusy else { return }
        view.endEditing(true)

        let username = (usernameField.text ?? "").trimmingCharacters(in: .whitespaces)
        let password = passwordField.text ?? ""
        let captcha = (captchaField.text ?? "").trimmingCharacters(in: .whitespaces)

        guard !username.isEmpty else {
            showMessage("请输入用户名")
            return
        }
        guard !password.isEmpty else {
            showMessage("请输入密码")
            return
        }
        if needsCaptcha && captcha.isEmpty {
            showMessage("请输入验证码")
            return
        }
        guard let client = loginClient else {
            showMessage("连接尚未就绪，请稍候或检查代理设置")
            return
        }

        showMessage("")
        setBusy(true)

        Task {
            defer { setBusy(false) }
            do {
                var unitCode = AppSettings.shared.server.unitCode
                if AppSettings.shared.autoUnitCode,
                   let detected = try? await client.fetchUnitCode(),
                   !detected.isEmpty {
                    unitCode = detected
                    AppSettings.shared.server.unitCode = detected
                }
                let sessionID = try await client.login(
                    username: username,
                    password: password,
                    captcha: captcha,
                    unitCode: unitCode
                )
                let settings = AppSettings.shared
                settings.username = username
                if let account = AccountStore.shared.currentAccount, account.username == username {
                    AccountStore.shared.savePassword(password, for: account)
                }
                if rememberSwitch.isOn {
                    settings.savedPassword = password
                    settings.biometricsEnabled = true
                } else {
                    settings.savedPassword = ""
                    settings.biometricsEnabled = false
                }
                guard let base = ProxyManager.shared.baseURL else {
                    throw OALoginError.network("本地代理已断开")
                }
                // 建立原生接口需要的会话 Cookie
                await (try? client.establishSession(bsessionID: sessionID))
                settings.hasSession = true
                if let base = ProxyManager.shared.baseURL {
                    let probe = OAAPI(baseURL: base)
                    if let context = try? await probe.fetchContext() {
                        OASession.shared.update(context: context)
                        let account = AccountStore.shared.upsert(
                            username: username,
                            displayName: context.userName,
                            orgName: context.orgName,
                            host: settings.server.host,
                            port: settings.server.port
                        )
                        AccountStore.shared.savePassword(password, for: account)
                    }
                }
                RootCoordinator.shared.showWorkspace(baseURL: base, sessionID: sessionID)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                showMessage(message)
                if needsCaptcha {
                    await loadCaptcha()
                }
            }
        }
    }
}

extension LoginViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === usernameField {
            passwordField.becomeFirstResponder()
        } else if textField === passwordField {
            if needsCaptcha {
                captchaField.becomeFirstResponder()
            } else {
                didTapLogin()
            }
        } else {
            didTapLogin()
        }
        return true
    }
}
