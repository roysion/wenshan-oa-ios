import UIKit
import QuickLook

/// 公文详情：原生渲染基本信息、意见、附件
final class DocDetailViewController: UIViewController {
    private let api: OAAPI
    private let item: OADocItem

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let errorLabel = UILabel()
    private let retryButton = SecondaryButton()

    private var detail: OADocDetail?
    private var attachments: [OAAttachment] = []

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
        load()
    }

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

        let titleLabel = UILabel()
        titleLabel.text = item.title
        titleLabel.font = .systemFont(ofSize: 19, weight: .semibold)
        titleLabel.textColor = Theme.text
        titleLabel.numberOfLines = 0
        stack.addArrangedSubview(titleLabel)

        // 标签
        let tags = UIStackView()
        tags.axis = .horizontal
        tags.spacing = 6
        if item.isExternal {
            tags.addArrangedSubview(makeTag("外部来文", color: Theme.brand))
        } else {
            tags.addArrangedSubview(makeTag("内部来文", color: Theme.success))
        }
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

    @objc private func load() {
        spinner.startAnimating()
        spinner.isHidden = false
        errorLabel.isHidden = true
        retryButton.isHidden = true

        let api = self.api
        let rowID = item.id
        Task {
            var detailResult: OADocDetail?
            var opinionResult: [OAOpinion] = []
            var attachResult: [OAAttachment] = []
            var errorMessage: String?

            do {
                detailResult = try await api.fetchDetail(rowID: rowID)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            opinionResult = (try? await api.fetchOpinions(mainID: rowID)) ?? []
            attachResult = (try? await api.fetchAttachments(rowID: rowID)) ?? []

            await MainActor.run {
                self.spinner.stopAnimating()
                self.spinner.isHidden = true
                if let errorMessage {
                    self.errorLabel.text = errorMessage
                    self.errorLabel.isHidden = false
                    self.retryButton.isHidden = false
                }
                self.detail = detailResult
                self.attachments = attachResult
                self.render(opinions: opinionResult)
            }
        }
    }

    private func render(opinions: [OAOpinion]) {
        // 先清掉加载态控件之后追加的内容（从第 3 个开始）
        while stack.arrangedSubviews.count > 5 {
            guard let last = stack.arrangedSubviews.last else { break }
            stack.removeArrangedSubview(last)
            last.removeFromSuperview()
        }

        if let detail {
            stack.addArrangedSubview(makeInfoCard(detail))
        }

        if !attachments.isEmpty {
            stack.addArrangedSubview(makeSectionTitle("附件（\(attachments.count)）"))
            stack.addArrangedSubview(makeAttachmentCard())
        }

        if !opinions.isEmpty {
            stack.addArrangedSubview(makeSectionTitle("意见记录"))
            stack.addArrangedSubview(makeOpinionCard(opinions))
        }

        if attachments.isEmpty && opinions.isEmpty && detail == nil && errorLabel.isHidden {
            stack.addArrangedSubview(makeSectionTitle("暂无更多信息"))
        }
    }

    private func makeSectionTitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = Theme.textSecondary
        return label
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
        if !detail.title.isEmpty { pairs.append(("文件标题", detail.title)) }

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

        for attachment in attachments {
            let button = UIButton(type: .system)
            var configuration = UIButton.Configuration.plain()
            configuration.title = attachment.name
            configuration.image = UIImage(systemName: "doc")
            configuration.imagePadding = 8
            configuration.baseForegroundColor = Theme.text
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.systemFont(ofSize: 14)
                return outgoing
            }
            button.configuration = configuration
            button.contentHorizontalAlignment = .leading
            button.heightAnchor.constraint(equalToConstant: 44).isActive = true
            button.addAction(UIAction { [weak self] _ in
                self?.downloadAttachment(attachment)
            }, for: .touchUpInside)
            rows.addArrangedSubview(button)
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

            let group = UIStackView(arrangedSubviews: [header, body])
            group.axis = .vertical
            group.spacing = 4
            rows.addArrangedSubview(group)
        }
        return card
    }

    private func downloadAttachment(_ attachment: OAAttachment) {
        Haptics.tap()
        guard let fileID = attachment.fileId ?? Optional(attachment.id), let url = api.downloadURL(fileID: fileID) else {
            showAlert(title: "无法下载", message: "附件地址解析失败")
            return
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        spinner.startAnimating()
        spinner.isHidden = false
        Task {
            defer {
                spinner.stopAnimating()
                spinner.isHidden = true
            }
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                let destination = FileManager.default.temporaryDirectory
                    .appendingPathComponent(attachment.name.isEmpty ? "attachment" : attachment.name)
                try data.write(to: destination)
                let activity = UIActivityViewController(activityItems: [destination], applicationActivities: nil)
                if let popover = activity.popoverPresentationController {
                    popover.sourceView = view
                    popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
                }
                present(activity, animated: true)
            } catch {
                showAlert(title: "下载失败", message: error.localizedDescription)
            }
        }
    }
}
