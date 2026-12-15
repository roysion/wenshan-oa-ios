import UIKit

/// 添加账号：可以填写与当前不同的服务器地址 / 端口，登录成功后登记为新账号
final class AddAccountViewController: UIViewController {
    private let hostField = InsetTextField()
    private let portField = InsetTextField()
    private let usernameField = InsetTextField()
    private let passwordField = InsetTextField()
    private let captchaField = InsetTextField()
    private let captchaImageView = UIImageView()
    private let captchaButton = UIButton(type: .custom)
    private let captchaRow = UIStackView()
    private let loginButton = PrimaryButton()
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var client: OALoginClient?
    private var needsCaptcha = true
    private var preparedHost: String?
    private var preparedPort: Int?
    private var originalServer: OAServerConfig?
    private var isBusy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "添加账号"
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(didTapCancel))
        buildUI()

        let server = AppSettings.shared.server
        hostField.text = server.host
        portField.text = String(server.port)
        usernameField.text = ""
        originalServer = server
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if client == nil {
            Task { await prepare() }
        }
    }

    // MARK: - UI

    private func buildUI() {
        hostField.placeholder = "服务器地址，例如 59.216.223.139"
        hostField.keyboardType = .URL
        portField.placeholder = "端口，例如 7063 / 7083"
        portField.keyboardType = .numberPad
        usernameField.placeholder = "用户名"
        usernameField.textContentType = .username
        passwordField.placeholder = "密码"
        passwordField.isSecureTextEntry = true
        passwordField.textContentType = .password
        captchaField.placeholder = "验证码"
        captchaField.autocapitalizationType = .none

        captchaImageView.contentMode = .scaleAspectFit
        captchaImageView.layer.cornerRadius = 6
        captchaImageView.clipsToBounds = true
        captchaImageView.backgroundColor = Theme.fieldBackground
        captchaButton.addSubview(captchaImageView)
        captchaImageView.pinToEdges(of: captchaButton)
        captchaButton.layer.cornerRadius = 6
        captchaButton.clipsToBounds = true
        captchaButton.addTarget(self, action: #selector(didTapCaptcha), for: .touchUpInside)
        captchaButton.translatesAutoresizingMaskIntoConstraints = false
        captchaButton.widthAnchor.constraint(equalToConstant: 92).isActive = true
        captchaButton.heightAnchor.constraint(equalToConstant: 44).isActive = true

        captchaRow.addArrangedSubview(captchaField)
        captchaRow.addArrangedSubview(captchaButton)
        captchaRow.axis = .horizontal
        captchaRow.spacing = 10
        captchaRow.alignment = .center

        loginButton.setTitle("登录并添加", for: .normal)
        loginButton.addTarget(self, action: #selector(didTapLogin), for: .touchUpInside)

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = Theme.textSecondary
        statusLabel.numberOfLines = 0
        statusLabel.text = "支持不同地址 / 端口：先登录新服务器，成功后会自动登记为独立账号。"

        spinner.hidesWhenStopped = true
        spinner.color = Theme.textTertiary

        let stack = UIStackView(arrangedSubviews: [
            hostField, portField, usernameField, passwordField, captchaRow,
            loginButton, statusLabel, spinner,
        ])
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = UIScrollView()
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -20),
        ])
    }

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        loginButton.isEnabled = !busy
        loginButton.setTitle(busy ? "处理中…" : "登录并添加", for: .normal)
    }

    private func showMessage(_ text: String, color: UIColor = Theme.textSecondary) {
        statusLabel.text = text
        statusLabel.textColor = color
    }

    // MARK: - 会话准备

    private func currentInput() -> (host: String, port: Int)? {
        let host = (hostField.text ?? "").trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else {
            showMessage("请填写服务器地址", color: Theme.danger)
            return nil
        }
        guard let port = Int((portField.text ?? "").trimmingCharacters(in: .whitespaces)), (1...65535).contains(port) else {
            showMessage("端口无效", color: Theme.danger)
            return nil
        }
        return (host, port)
    }

    /// 把本地代理指向目标服务器（地址/端口变化时重建）
    private func prepare(force: Bool = false) async -> Bool {
        guard let target = currentInput() else { return false }
        if !force, preparedHost == target.host, preparedPort == target.port, self.client != nil {
            return true
        }

        spinner.startAnimating()
        showMessage("正在连接 \(target.host):\(target.port)…")
        AppSettings.shared.server.host = target.host
        AppSettings.shared.server.port = target.port
        AppSettings.shared.server.unitCode = AppSettings.shared.cachedUnitCode(host: target.host, port: target.port) ?? "" 
        await ProxyManager.shared.restartAfterSettingsChange()
        spinner.stopAnimating()

        guard let base = ProxyManager.shared.baseURL else {
            showMessage("无法连接该服务器，请检查地址/端口与代理设置", color: Theme.danger)
            return false
        }
        let client = OALoginClient(baseURL: base)
        self.client = client
        preparedHost = target.host
        preparedPort = target.port

        if AppSettings.shared.autoUnitCode,
           let detected = try? await client.fetchUnitCode(),
           !detected.isEmpty {
            AppSettings.shared.server.unitCode = detected
            AppSettings.shared.cacheUnitCode(detected, host: target.host, port: target.port)
            showMessage("已识别机构码：\(detected)")
        }
        if let settings = try? await client.fetchSettings() {
            needsCaptcha = settings.needsCaptcha
            captchaRow.isHidden = !needsCaptcha
        }
        await loadCaptcha()
        return true
    }

    private func loadCaptcha() async {
        guard let client else { return }
        do {
            let data = try await client.fetchCaptchaImage()
            if let image = UIImage(data: data) {
                captchaImageView.image = image
            }
            captchaField.text = ""
        } catch {
            showMessage("验证码加载失败：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)", color: Theme.danger)
        }
    }

    // MARK: - 动作

    @objc private func didTapCaptcha() {
        Task { await loadCaptcha() }
    }

    @objc private func didTapCancel() {
        restoreOriginalServerIfNeeded()
        dismiss(animated: true)
    }

    private func restoreOriginalServerIfNeeded() {
        guard let original = originalServer else { return }
        AppSettings.shared.server = original
        Task { await ProxyManager.shared.restartAfterSettingsChange() }
    }

    @objc private func didTapLogin() {
        guard !isBusy else { return }
        view.endEditing(true)

        let username = (usernameField.text ?? "").trimmingCharacters(in: .whitespaces)
        let password = passwordField.text ?? ""
        let captcha = (captchaField.text ?? "").trimmingCharacters(in: .whitespaces)

        guard !username.isEmpty, !password.isEmpty else {
            showMessage("请填写用户名和密码", color: Theme.danger)
            return
        }
        if needsCaptcha && captcha.isEmpty {
            showMessage("请填写验证码", color: Theme.danger)
            return
        }

        setBusy(true)
        Task {
            defer { setBusy(false) }
            guard await prepare() else { return }
            guard let client else { return }

            var unitCode = AppSettings.shared.server.unitCode
            if AppSettings.shared.autoUnitCode,
               let detected = try? await client.fetchUnitCode(),
               !detected.isEmpty {
                unitCode = detected
                AppSettings.shared.server.unitCode = detected
            }

            do {
                let sessionID = try await client.login(
                    username: username,
                    password: password,
                    captcha: captcha,
                    unitCode: unitCode
                )
                await (try? client.establishSession(bsessionID: sessionID))

                let server = AppSettings.shared.server
                var displayName = ""
                var orgName = ""
                if let base = ProxyManager.shared.baseURL {
                    let probe = OAAPI(baseURL: base)
                    if let context = try? await probe.fetchContext() {
                        displayName = context.userName
                        orgName = context.orgName
                        OASession.shared.update(context: context)
                    }
                }

                AppSettings.shared.username = username
                AppSettings.shared.hasSession = true
                let account = AccountStore.shared.upsert(
                    username: username,
                    displayName: displayName,
                    orgName: orgName,
                    host: server.host,
                    port: server.port
                )
                AccountStore.shared.savePassword(password, for: account)

                await MainActor.run {
                    guard let base = ProxyManager.shared.baseURL else {
                        showMessage("本地代理异常，请重试", color: Theme.danger)
                        return
                    }
                    OASession.shared.configure(baseURL: base)
                    if let root = self.view.window?.rootViewController {
                        root.dismiss(animated: false) {
                            RootCoordinator.shared.showWorkspace(baseURL: base, sessionID: sessionID)
                        }
                    } else {
                        RootCoordinator.shared.showWorkspace(baseURL: base, sessionID: sessionID)
                    }
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    showMessage(message, color: Theme.danger)
                    Task { await loadCaptcha() }
                }
            }
        }
    }
}
