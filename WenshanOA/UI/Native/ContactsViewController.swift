import UIKit

/// 通讯录：按组织架构逐级下钻，人员可拨号 / 发短信 / 复制
final class ContactsViewController: UIViewController {
    private let parentID: String?
    private let parentName: String
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var nodes: [OAOrgNode] = []
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var searchText = ""
    private var searchController: UISearchController!

    init(parentID: String? = nil, parentName: String = "通讯录") {
        self.parentID = parentID
        self.parentName = parentName
        super.init(nibName: nil, bundle: nil)
        title = parentName
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        buildTable()
        load()
    }

    private func buildTable() {
        tableView.backgroundColor = Theme.background
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.pinToEdges(of: view)

        if #available(iOS 15, *) {
            // 只有第一层提供搜索（服务端不支持全局搜索，这里过滤当前层）
            searchController = UISearchController(searchResultsController: nil)
            searchController.searchResultsUpdater = self
            searchController.obscuresBackgroundDuringPresentation = false
            searchController.searchBar.placeholder = "搜索本层组织或人员"
            searchController.searchBar.searchBarStyle = .minimal
            navigationItem.searchController = searchController
        }

        spinner.color = Theme.textTertiary
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    private func load() {
        guard let api = OASession.shared.api else { return }
        spinner.startAnimating()
        let parent = parentID
        Task {
            do {
                let result: [OAOrgNode]
                if let parent {
                    result = try await api.fetchOrgChildren(orgID: parent)
                } else {
                    result = try await api.fetchOrgRoot()
                }
                await MainActor.run {
                    self.spinner.stopAnimating()
                    self.nodes = result
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run {
                    self.spinner.stopAnimating()
                    self.showAlert(title: "加载失败", message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                }
            }
        }
    }

    private var visibleNodes: [OAOrgNode] {
        guard !searchText.isEmpty else { return nodes }
        return nodes.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }
}

extension ContactsViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        visibleNodes.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        let node = visibleNodes[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = node.name
        content.textProperties.font = .systemFont(ofSize: 16)
        let isPerson = node.isPerson
        content.secondaryText = isPerson ? "人员" : kindText(node.kind)
        content.secondaryTextProperties.color = Theme.textTertiary
        content.image = UIImage(systemName: isPerson ? "person.crop.circle" : (node.isParent ? "folder" : "building.2"))
        content.imageProperties.tintColor = isPerson ? Theme.brand : Theme.textSecondary
        cell.contentConfiguration = content
        cell.accessoryType = (isPerson || !node.isParent) ? .none : .disclosureIndicator
        return cell
    }

    private func kindText(_ kind: String) -> String {
        switch kind {
        case "ogn", "org": return "机构"
        case "dpt": return "部门"
        case "pos": return "岗位"
        case "psm": return "人员"
        default: return ""
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let node = visibleNodes[indexPath.row]
        Haptics.tap()
        if node.isPerson, let personID = node.personId, !personID.isEmpty {
            showPerson(personID: personID, fallbackName: node.name)
        } else if node.isParent {
            let child = ContactsViewController(parentID: node.id, parentName: node.name)
            navigationController?.pushViewController(child, animated: true)
        }
    }

    private func showPerson(personID: String, fallbackName: String) {
        guard let api = OASession.shared.api else { return }
        spinner.startAnimating()
        Task {
            do {
                let person = try await api.fetchPerson(personID: personID)
                await MainActor.run {
                    self.spinner.stopAnimating()
                    self.presentPerson(person, fallbackName: fallbackName)
                }
            } catch {
                await MainActor.run {
                    self.spinner.stopAnimating()
                    self.showAlert(title: "无法读取联系方式", message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                }
            }
        }
    }

    private func presentPerson(_ person: OAPerson, fallbackName: String) {
        let name = person.name.isEmpty ? fallbackName : person.name
        var lines: [String] = []
        if !person.phone.isEmpty { lines.append("手机：\(person.phone)") }
        if !person.mobile2.isEmpty { lines.append("办公：\(person.mobile2)") }
        if !person.email.isEmpty { lines.append("邮箱：\(person.email)") }
        if !person.code.isEmpty { lines.append("账号：\(person.code)") }
        let message = lines.isEmpty ? "没有登记联系方式" : lines.joined(separator: "\n")

        let sheet = UIAlertController(title: name, message: message, preferredStyle: .actionSheet)
        if !person.phone.isEmpty, let url = URL(string: "tel://\(person.phone)") {
            sheet.addAction(UIAlertAction(title: "拨打电话", style: .default) { _ in UIApplication.shared.open(url) })
            if let sms = URL(string: "sms://\(person.phone)") {
                sheet.addAction(UIAlertAction(title: "发送短信", style: .default) { _ in UIApplication.shared.open(sms) })
            }
            sheet.addAction(UIAlertAction(title: "复制号码", style: .default) { _ in
                UIPasteboard.general.string = person.phone
                Haptics.success()
            })
        }
        sheet.addAction(UIAlertAction(title: "关闭", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }
}

extension ContactsViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        searchText = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        tableView.reloadData()
    }
}
