import UIKit

/// 收文管理：按门户的分组列出全部收文功能，点进去都是原生列表
final class ReceiveDocMenuViewController: UIViewController {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    private struct Item {
        let title: String
        let subtitle: String?
        let source: OAListSource?
        let special: Special?
        var showsCount: Bool = false
        enum Special { case historyYears, starred }
    }

    private var sections: [(title: String, items: [Item])] = []
    private var counts: [OAListSource: Int] = [:]
    private var didLoadCounts = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didLoadCounts {
            didLoadCounts = true
            loadCounts()
        }
    }

    private func loadCounts() {
        guard let api = OASession.shared.api else { return }
        let context = OASession.shared.context
        let sources: [OAListSource] = [
            .waitRecv(fenlei: "1"), .waitRecv(fenlei: "2"), .waitRecv(fenlei: "4"),
            .waitRecv(fenlei: "3"), .innerWait,
        ]
        Task {
            var result: [OAListSource: Int] = [:]
            await withTaskGroup(of: (OAListSource, Int).self) { group in
                for source in sources {
                    group.addTask { (source, await api.fetchCount(source: source, context: context)) }
                }
                for await (source, count) in group {
                    result[source] = count
                }
            }
            await MainActor.run {
                self.counts = result
                self.tableView.reloadData()
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "收文管理"
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true
        buildTable()
        buildSections()
        NotificationCenter.default.addObserver(
            forName: .oaContextLoaded,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.tableView.reloadData()
        }
    }

    private func buildTable() {
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.pinToEdges(of: view)
    }

    private func buildSections() {
        sections = [
            (
                "来文登记",
                [
                    Item(title: "各单位来文", subtitle: "收到的全部来文", source: .unitSend, special: nil),
                    Item(title: "已登记来文", subtitle: "已完成登记的收文", source: .registeredRecv, special: nil),
                    Item(title: "历史已登记来文", subtitle: "按年度归档", source: nil, special: .historyYears),
                    Item(title: "删除收文", subtitle: "本年度已删除", source: .deletedRecv, special: nil),
                    Item(title: "提醒", subtitle: "催办与提醒", source: .remindDoc, special: nil),
                ]
            ),
            (
                "待阅",
                [
                    Item(title: "待阅上级来文", subtitle: nil, source: .waitRecv(fenlei: "1"), special: nil, showsCount: true),
                    Item(title: "待阅其他来文", subtitle: nil, source: .waitRecv(fenlei: "2"), special: nil, showsCount: true),
                    Item(title: "待阅会议通知", subtitle: nil, source: .waitRecv(fenlei: "4"), special: nil, showsCount: true),
                    Item(title: "待阅信息", subtitle: nil, source: .waitRecv(fenlei: "3"), special: nil, showsCount: true),
                    Item(title: "待阅内部来文", subtitle: nil, source: .innerWait, special: nil, showsCount: true),
                ]
            ),
            (
                "已阅",
                [
                    Item(title: "已阅上级来文", subtitle: nil, source: .readedRecv(fenlei: "1"), special: nil),
                    Item(title: "已阅其他来文", subtitle: nil, source: .readedRecv(fenlei: "2"), special: nil),
                    Item(title: "已阅会议通知", subtitle: nil, source: .readedRecv(fenlei: "4"), special: nil),
                    Item(title: "已阅信息", subtitle: nil, source: .readedRecv(fenlei: "3"), special: nil),
                    Item(title: "已阅内部来文", subtitle: nil, source: .innerReaded, special: nil),
                ]
            ),
            (
                "提醒与关注",
                [
                    Item(title: "领导批示提醒", subtitle: "领导已批示的公文", source: .leaderRemind, special: nil),
                    Item(title: "重点关注列表", subtitle: "已星标关注", source: nil, special: .starred),
                ]
            ),
        ]
    }

    private func open(_ source: OAListSource) {
        Haptics.tap()
        let list = DocListViewController(source: source)
        navigationController?.pushViewController(list, animated: true)
    }

    private func chooseHistoryYear() {
        let sheet = UIAlertController(title: "选择年度", message: "历史归档只保留更早年份", preferredStyle: .actionSheet)
        let current = Calendar.current.component(.year, from: Date())
        for year in stride(from: 2023, through: 2018, by: -1) where year < current {
            sheet.addAction(UIAlertAction(title: "\(year) 年", style: .default) { [weak self] _ in
                self?.open(.historyRegistered(year: String(year)))
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func openStarredFallback() {
        let alert = UIAlertController(
            title: "重点关注列表",
            message: "该列表是门户的低代码私有接口，直接调用会被服务端拒绝。可以用网页模式打开查看。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "网页模式查看", style: .default) { [weak self] _ in
            self?.openWebFallback()
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func openWebFallback() {
        guard let base = ProxyManager.shared.baseURL else {
            showAlert(title: "未连接", message: "本地代理尚未就绪")
            return
        }
        let start = base.appendingPathComponent("/bsys/portal/indexAction")
        let web = WebFallbackViewController(startURL: start)
        let nav = UINavigationController(rootViewController: web)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }
}

extension ReceiveDocMenuViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].title
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let item = sections[indexPath.section].items[indexPath.row]

        var content = UIListContentConfiguration.subtitleCell()
        content.text = item.title
        content.textProperties.font = .systemFont(ofSize: 16)
        content.secondaryText = item.subtitle
        content.secondaryTextProperties.color = Theme.textTertiary
        content.secondaryTextProperties.font = .systemFont(ofSize: 12)
        content.image = UIImage(systemName: icon(for: item))
        content.imageProperties.tintColor = Theme.brand
        cell.contentConfiguration = content
        if item.showsCount, let source = item.source, counts[source] != nil {
            let count = counts[source] ?? 0
            if count > 0 {
                let badge = UILabel()
                badge.text = count >= 99 ? "99+" : "\(count)"
                badge.font = .systemFont(ofSize: 13, weight: .semibold)
                badge.textColor = .white
                badge.backgroundColor = Theme.danger
                badge.textAlignment = .center
                badge.layer.cornerRadius = 10
                badge.layer.masksToBounds = true
                let width = max(20, badge.intrinsicContentSize.width + 12)
                badge.frame = CGRect(x: 0, y: 0, width: width, height: 20)
                cell.accessoryView = badge
            } else {
                cell.accessoryView = nil
                cell.accessoryType = .disclosureIndicator
            }
        } else {
            cell.accessoryView = nil
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    private func icon(for item: Item) -> String {
        if let subtitle = item.subtitle, !subtitle.isEmpty { return "doc.text" }
        if item.title.contains("会议") { return "calendar" }
        if item.title.contains("信息") { return "envelope.open" }
        if item.title.contains("内部") { return "building.2" }
        if item.title.contains("领导") { return "checkmark.seal" }
        return "doc"
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = sections[indexPath.section].items[indexPath.row]
        if let source = item.source {
            open(source)
        } else if let special = item.special {
            switch special {
            case .historyYears: chooseHistoryYear()
            case .starred: openStarredFallback()
            }
        }
    }
}
