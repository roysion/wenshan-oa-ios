import UIKit
import QuickLook

/// 公文详情：正式文件（正文）+ 附件 + 基本信息 + 意见
final class DocDetailViewController: UIViewController {
    private let api: OAAPI
    private let item: OADocItem

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let errorLabel = UILabel()
    private let retryButton = SecondaryButton()
    private let downloadOverlay = UIView()
    private let downloadLabel = UILabel()

    private var detail: OADocDetail?
    private var attachments: [OAAttachment] = []
    private var mainDocument: OAAttachment?
    private var previewer: FilePreviewer?

    init(api: OAAPI, item: OADocItem) {
        self.api = api
        self.item = item
        super.init(nibName: nil, bundle: nil)
        title = "公文详情"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        buildUI()
        buildStarButton()
        LibraryStore.shared.record(item)
        load()
    }

    private func buildStarButton() {
        updateStarButton()
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: LibraryStore.shared.isStarred(item.id) ? "star.fill" : "star"),
            style: .plain,
            target: self,
            action: #selector(didTapStar)
        )
    }

    private func updateStarButton() {
        let starred = LibraryStore.shared.isStarred(item.id)
        navigationItem.rightBarButtonItem?.image = UIImage(systemName: starred ? "star.fill" : "star")
        navigationItem.rightBarButtonItem?.tintColor = starred ? UIColor.systemOrange : Theme.text
    }

    @objc private func didTapStar() {
        let starred = LibraryStore.shared.toggleStar(item)
        updateStarButton()
        Haptics.select()
        if starred { Haptics.success() }
    }

    // MARK: - 界面

    private func buildUI() {
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -32),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
        ])

        // 标题：可点击查看正式文件
        let titleButton = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.title = item.title
        configuration.baseForegroundColor = Theme.text
        configuration.contentInsets = .zero
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 19, weight: .semibold)
            return outgoing
        }
        titleButton.configuration = configuration
        titleButton.contentHorizontalAlignment = .leading
        titleButton.titleLabel?.numberOfLines = 0
        titleButton.titleLabel?.lineBreakMode = .byWordWrapping
        titleButton.addTarget(self, action: #selector(didTapTitle), for: .touchUpInside)
        stack.addArrangedSubview(titleButton)
        makeCopyable(titleButton, text: item.title)

        let hint = UILabel()
        hint.text = "点击标题可查看正式文件"
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = Theme.textTertiary
        stack.addArrangedSubview(hint)

        // 标签
        let tags = UIStackView()
        tags.axis = .horizontal
        tags.spacing = 6
        tags.addArrangedSubview(makeTag(item.isExternal ? "外部来文" : "内部来文", color: item.isExternal ? Theme.brand : Theme.success))
        if item.attachCount > 0 {
            tags.addArrangedSubview(makeTag("附件 \(item.attachCount)", color: Theme.textSecondary))
        }
        tags.addArrangedSubview(UIView())
        stack.addArrangedSubview(tags)

        spinner.color = Theme.textTertiary
        spinner.startAnimating()
        stack.addArrangedSubview(spinner)

        errorLabel.font = Theme.caption(13)
        errorLabel.textColor = Theme.danger
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        stack.addArrangedSubview(errorLabel)

        retryButton.setTitle("重新加载", for: .normal)
        retryButton.addTarget(self, action: #selector(load), for: .touchUpInside)
        retryButton.isHidden = true
        stack.addArrangedSubview(retryButton)

        buildDownloadOverlay()
    }

    private func buildDownloadOverlay() {
        downloadOverlay.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        downloadOverlay.isHidden = true
        downloadOverlay.translatesAutoresizingMaskIntoConstraints = false

        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false

        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.startAnimating()
        indicator.color = Theme.brand

        downloadLabel.text = "正在下载…"
        downloadLabel.font = Theme.caption(13)
        downloadLabel.textColor = Theme.textSecondary

        let row = UIStackView(arrangedSubviews: [indicator, downloadLabel])
        row.axis = .horizontal
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        row.pinToEdges(of: card, insets: UIEdgeInsets(top: 16, left: 18, bottom: 16, right: 18))

        downloadOverlay.addSubview(card)
        view.addSubview(downloadOverlay)
        downloadOverlay.pinToEdges(of: view)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: downloadOverlay.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: downloadOverlay.centerYAnchor),
        ])
    }

    private var copyDelegates: [CopyMenuDelegate] = []

    @discardableResult
    private func makeCopyable(_ view: UIView, text: String) -> UIView {
        guard !text.isEmpty else { return view }
        view.isUserInteractionEnabled = true
        let delegate = CopyMenuDelegate(text: text)
        copyDelegates.append(delegate)
        view.addInteraction(UIContextMenuInteraction(delegate: delegate))
        return view
    }

    private func makeTag(_ text: String, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = color
        label.backgroundColor = color.withAlphaComponent(0.1)
        label.textAlignment = .center
        label.layer.cornerRadius = 5
        label.layer.masksToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.heightAnchor.constraint(equalToConstant: 22).isActive = true
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        return label
    }

    // MARK: - 数据

    @objc private func load() {
        spinner.isHidden = false
        spinner.startAnimating()
        errorLabel.isHidden = true
        retryButton.isHidden = true

        let api = self.api
        Task {
            var detailResult: OADocDetail?
            var opinionResult: [OAOpinion] = []
            var attachResult: [OAAttachment] = []
            var mainResult: OAAttachment?
            var errorMessage: String?

            do {
                detailResult = try await api.fetchDetail(item: self.item)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            opinionResult = (try? await api.fetchOpinions(item: self.item)) ?? []
            attachResult = (try? await api.fetchAttachments(item: self.item)) ?? []
            mainResult = try? await api.fetchMainDocument(item: self.item)

            await MainActor.run {
                self.spinner.stopAnimating()
                self.spinner.isHidden = true
                // 详情字段取不到不算致命错误：正文/附件仍可查看
                if let errorMessage, detailResult == nil, mainResult == nil, attachResult.isEmpty {
                    self.errorLabel.text = errorMessage
                    self.errorLabel.isHidden = false
                    self.retryButton.isHidden = false
                }
                self.detail = detailResult
                self.attachments = attachResult
                self.mainDocument = mainResult
                self.render(opinions: opinionResult)
            }
        }
    }

    private func render(opinions: [OAOpinion]) {
        while stack.arrangedSubviews.count > 6 {
            guard let last = stack.arrangedSubviews.last else { break }
            stack.removeArrangedSubview(last)
            last.removeFromSuperview()
        }

        if let main = mainDocument {
            stack.addArrangedSubview(makeDocumentCard(main))
        }

        if let detail {
            stack.addArrangedSubview(makeInfoCard(detail))
        }

        if !attachments.isEmpty {
            stack.addArrangedSubview(makeSectionTitle("附件（\(attachments.count)）"))
            stack.addArrangedSubview(makeAttachmentCard())
        } else if mainDocument == nil {
            stack.addArrangedSubview(makeSectionTitle("未找到正文或附件文件"))
        }

        if !opinions.isEmpty {
            stack.addArrangedSubview(makeSectionTitle("意见记录"))
            stack.addArrangedSubview(makeOpinionCard(opinions))
        }
    }

    private func makeSectionTitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = Theme.textSecondary
        return label
    }

    /// 正式文件卡片
    private func makeDocumentCard(_ document: OAAttachment) -> UIView {
        let card = ShadowView()
        card.isUserInteractionEnabled = true

        let icon = UIImageView(image: UIImage(systemName: "doc.richtext"))
        icon.tintColor = Theme.brand
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 26).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let name = UILabel()
        name.text = document.name
        name.font = .systemFont(ofSize: 14, weight: .medium)
        name.textColor = Theme.text
        name.numberOfLines = 2

        let sub = UILabel()
        sub.text = ["正式文件", document.sizeText].filter { !$0.isEmpty }.joined(separator: " · ")
        sub.font = .systemFont(ofSize: 11)
        sub.textColor = Theme.textTertiary

        let textStack = UIStackView(arrangedSubviews: [name, sub])
        textStack.axis = .vertical
        textStack.spacing = 3

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = Theme.textTertiary
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.widthAnchor.constraint(equalToConstant: 12).isActive = true

        let row = UIStackView(arrangedSubviews: [icon, textStack, chevron])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        row.pinToEdges(of: card, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))

        let tap = UITapGestureRecognizer(target: self, action: #selector(didTapMainDocument))
        card.addGestureRecognizer(tap)
        return card
    }

    private func makeInfoCard(_ detail: OADocDetail) -> UIView {
        let card = ShadowView()
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 10
        rows.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(rows)
        rows.pinToEdges(of: card, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        var pairs: [(String, String)] = []
        if !detail.sendDept.isEmpty { pairs.append(("来文单位", detail.sendDept)) }
        if let no = detail.recvNo, !no.isEmpty { pairs.append(("来文字号", no)) }
        if let office = detail.officeNumber, !office.isEmpty { pairs.append(("办文号", office)) }
        if let urgency = detail.urgency, !urgency.isEmpty { pairs.append(("紧急程度", urgency)) }
        if let secret = detail.secret, !secret.isEmpty { pairs.append(("密级", secret)) }
        if let date = detail.recvDate { pairs.append(("来文日期", formatter.string(from: date))) }
        if let date = detail.sendDate { pairs.append(("发送时间", formatter.string(from: date))) }

        for (index, pair) in pairs.enumerated() {
            let keyLabel = UILabel()
            keyLabel.text = pair.0
            keyLabel.font = Theme.caption(13)
            keyLabel.textColor = Theme.textTertiary
            keyLabel.translatesAutoresizingMaskIntoConstraints = false
            keyLabel.widthAnchor.constraint(equalToConstant: 68).isActive = true

            let valueLabel = UILabel()
            valueLabel.text = pair.1
            valueLabel.font = .systemFont(ofSize: 14)
            valueLabel.textColor = Theme.text
            valueLabel.numberOfLines = 0

            makeCopyable(valueLabel, text: pair.1)
            let row = UIStackView(arrangedSubviews: [keyLabel, valueLabel])
            row.axis = .horizontal
            row.spacing = 8
            row.alignment = .top
            rows.addArrangedSubview(row)

            if index < pairs.count - 1 {
                rows.addArrangedSubview(HairlineView())
            }
        }
        return card
    }

    private func makeAttachmentCard() -> UIView {
        let card = ShadowView()
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 0
        rows.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(rows)
        rows.pinToEdges(of: card, insets: UIEdgeInsets(top: 6, left: 14, bottom: 6, right: 14))

        for (index, attachment) in attachments.enumerated() {
            let button = UIButton(type: .system)
            var configuration = UIButton.Configuration.plain()
            configuration.title = attachment.name
            configuration.subtitle = attachment.sizeText
            configuration.image = UIImage(systemName: "paperclip")
            configuration.imagePadding = 8
            configuration.baseForegroundColor = Theme.text
            configuration.titleAlignment = .leading
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.systemFont(ofSize: 14)
                return outgoing
            }
            configuration.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.systemFont(ofSize: 11)
                outgoing.foregroundColor = Theme.textTertiary
                return outgoing
            }
            button.configuration = configuration
            button.contentHorizontalAlignment = .leading
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
            button.accessibilityIdentifier = attachment.id
            button.addAction(UIAction { [weak self] _ in
                self?.open(attachment: attachment)
            }, for: .touchUpInside)
            rows.addArrangedSubview(button)

            if index < attachments.count - 1 {
                rows.addArrangedSubview(HairlineView())
            }
        }
        return card
    }

    private func makeOpinionCard(_ opinions: [OAOpinion]) -> UIView {
        let card = ShadowView()
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 12
        rows.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(rows)
        rows.pinToEdges(of: card, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))

        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"

        for opinion in opinions {
            let header = UILabel()
            header.text = [opinion.role, opinion.writer, opinion.date.map { formatter.string(from: $0) }]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            header.font = .systemFont(ofSize: 12, weight: .medium)
            header.textColor = Theme.brand

            let body = UILabel()
            body.text = opinion.opinion
            body.font = .systemFont(ofSize: 14)
            body.textColor = Theme.text
            body.numberOfLines = 0

            makeCopyable(body, text: opinion.opinion)
            let group = UIStackView(arrangedSubviews: [header, body])
            group.axis = .vertical
            group.spacing = 4
            rows.addArrangedSubview(group)
        }
        return card
    }

    // MARK: - 操作

    @objc private func didTapTitle() {
        didTapMainDocument()
    }

    @objc private func didTapMainDocument() {
        guard let main = mainDocument else {
            showAlert(title: "没有找到正式文件", message: "这份公文可能没有可下载的正文文件，或者你还没有查看权限。")
            return
        }
        open(attachment: main)
    }

    private func open(attachment: OAAttachment) {
        Haptics.tap()
        showDownloadOverlay("正在下载 \(attachment.name)…")
        Task {
            do {
                let url = try await api.downloadFile(attachment: attachment)
                await MainActor.run {
                    self.hideDownloadOverlay()
                    self.preview(url: url)
                }
            } catch {
                await MainActor.run {
                    self.hideDownloadOverlay()
                    self.showAlert(
                        title: "下载失败",
                        message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    )
                }
            }
        }
    }

    private func preview(url: URL) {
        let previewer = FilePreviewer(url: url)
        self.previewer = previewer
        let controller = QLPreviewController()
        controller.dataSource = previewer
        controller.modalPresentationStyle = .fullScreen
        present(controller, animated: true)
    }

    private func showDownloadOverlay(_ text: String) {
        downloadLabel.text = text
        downloadOverlay.isHidden = false
        downloadOverlay.alpha = 0
        UIView.animate(withDuration: 0.15) {
            self.downloadOverlay.alpha = 1
        }
    }

    private func hideDownloadOverlay() {
        UIView.animate(withDuration: 0.15) {
            self.downloadOverlay.alpha = 0
        } completion: { _ in
            self.downloadOverlay.isHidden = true
        }
    }
}

/// QuickLook 数据源（持有文件 URL）
final class FilePreviewer: NSObject, QLPreviewControllerDataSource {
    private let url: URL
    init(url: URL) {
        self.url = url
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        url as NSURL
    }
}


/// 长按弹出「复制」菜单
final class CopyMenuDelegate: NSObject, UIContextMenuInteractionDelegate {
    private let text: String

    init(text: String) {
        self.text = text
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            let copy = UIAction(title: "复制", image: UIImage(systemName: "doc.on.doc")) { _ in
                UIPasteboard.general.string = self.text
                Haptics.success()
            }
            return UIMenu(title: "", children: [copy])
        }
    }
}
