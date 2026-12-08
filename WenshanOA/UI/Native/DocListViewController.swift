import UIKit

/// 公文列表（待阅上级 / 其他 / 会议 / 信息 / 内部 / 待审发文）
final class DocListViewController: UIViewController {
    let source: OAListSource

    private var items: [OADocItem] = []
    private var keywords = ""
    private var dateFilter = DateFilter()
    private let filterButton = UIButton(type: .system)
    private let filterBar = UIView()
    private var filterBarContainer: UIView?
    private var searchWorkItem: DispatchWorkItem?
    private let filterSummaryLabel = UILabel()
    private var searchController: UISearchController!
    private var page = 1
    private var isLoading = false
    private var hasMore = true
    private var lastLoadFailed = false

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private let emptyView = UIView()
    private let emptyLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    init(source: OAListSource) {
        self.source = source
        super.init(nibName: nil, bundle: nil)
        title = source.title
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = source.title
        navigationController?.navigationBar.prefersLargeTitles = true
        buildTable()
        buildEmptyState()
        buildSearch()
        buildFilterBar()
        refresh()
    }

    private func buildTable() {
        tableView.backgroundColor = Theme.background
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 92
        tableView.contentInset = UIEdgeInsets(top: 8, left: 0, bottom: 24, right: 0)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(DocCell.self, forCellReuseIdentifier: "DocCell")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.pinToEdges(of: view)

        refreshControl.tintColor = Theme.brand
        refreshControl.addTarget(self, action: #selector(refresh), for: .valueChanged)
        tableView.refreshControl = refreshControl

        spinner.hidesWhenStopped = true
        spinner.color = Theme.textTertiary
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
        ])
    }

    private func buildSearch() {
        searchController = UISearchController(searchResultsController: nil)
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "搜索文件标题"
        searchController.searchBar.searchBarStyle = .minimal
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "line.3.horizontal.decrease.circle")
        configuration.baseForegroundColor = Theme.text
        filterButton.configuration = configuration
        filterButton.addTarget(self, action: #selector(didTapFilter), for: .touchUpInside)
        filterButton.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: filterButton)
    }

    private func buildFilterBar() {
        filterBar.backgroundColor = Theme.brand.withAlphaComponent(0.08)
        filterBar.layer.cornerRadius = 8
        filterBar.isHidden = true
        filterBar.translatesAutoresizingMaskIntoConstraints = false

        filterSummaryLabel.font = .systemFont(ofSize: 12)
        filterSummaryLabel.textColor = Theme.brand
        filterSummaryLabel.translatesAutoresizingMaskIntoConstraints = false

        let clear = UIButton(type: .system)
        clear.setTitle("清除", for: .normal)
        clear.titleLabel?.font = .systemFont(ofSize: 12)
        clear.tintColor = Theme.brand
        clear.addTarget(self, action: #selector(didTapClearFilter), for: .touchUpInside)
        clear.translatesAutoresizingMaskIntoConstraints = false

        filterBar.addSubview(filterSummaryLabel)
        filterBar.addSubview(clear)
        NSLayoutConstraint.activate([
            filterSummaryLabel.leadingAnchor.constraint(equalTo: filterBar.leadingAnchor, constant: 10),
            filterSummaryLabel.centerYAnchor.constraint(equalTo: filterBar.centerYAnchor),
            clear.trailingAnchor.constraint(equalTo: filterBar.trailingAnchor, constant: -10),
            clear.centerYAnchor.constraint(equalTo: filterBar.centerYAnchor),
        ])

        let container = UIView()
        container.addSubview(filterBar)
        container.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 44)
        filterBar.frame = CGRect(x: 16, y: 6, width: max(0, view.bounds.width - 32), height: 32)
        filterBar.autoresizingMask = [.flexibleWidth]
        filterBarContainer = container
    }

    @objc private func didTapFilter() {
        Haptics.tap()
        let controller = DateFilterViewController(filter: dateFilter)
        controller.onApply = { [weak self] filter in
            guard let self else { return }
            self.dateFilter = filter
            self.refresh()
        }
        controller.onReset = { [weak self] in
            self?.dateFilter = DateFilter()
            self?.refresh()
        }
        let nav = UINavigationController(rootViewController: controller)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

    @objc private func didTapClearFilter() {
        dateFilter = DateFilter()
        refresh()
    }

    private func updateFilterBar() {
        let visible = dateFilter.isActive
        if visible {
            guard let container = filterBarContainer else { return }
            container.frame.size.width = tableView.bounds.width
            filterSummaryLabel.text = "日期筛选：\(dateFilter.summary)"
            tableView.tableHeaderView = container
        } else {
            tableView.tableHeaderView = nil
        }
    }

    private func buildEmptyState() {
        emptyView.isHidden = true
        emptyView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyView)

        let icon = UIImageView(image: UIImage(systemName: "tray"))
        icon.tintColor = Theme.textTertiary
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 44).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 44).isActive = true

        emptyLabel.text = "暂无数据"
        emptyLabel.font = Theme.body(15)
        emptyLabel.textColor = Theme.textTertiary
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [icon, emptyLabel])
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyView.addSubview(stack)

        NSLayoutConstraint.activate([
            emptyView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyView.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -60),
            emptyView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40),
            emptyView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -40),
            stack.topAnchor.constraint(equalTo: emptyView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: emptyView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: emptyView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: emptyView.trailingAnchor),
        ])
    }

    private var didWaitForContext = false

    @objc func refresh() {
        guard !isLoading else { return }
        if OASession.shared.context.ognID.isEmpty && !didWaitForContext {
            didWaitForContext = true
            OASession.shared.loadContextIfNeeded()
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                await MainActor.run { self.refresh() }
            }
            return
        }
        isLoading = true
        page = 1
        hasMore = true
        let current = source
        let context = OASession.shared.context
        let keyword = keywords
        let filterActive = dateFilter.isActive
        let requestedRows = filterActive ? 200 : 20
        guard let api = OASession.shared.api else {
            isLoading = false
            refreshControl.endRefreshing()
            return
        }
        Task {
            defer {
                isLoading = false
                refreshControl.endRefreshing()
            }
            do {
                let fetched = try await api.fetchDocuments(source: current, page: 1, rows: requestedRows, context: context, keywords: keyword)
                items = filterActive ? fetched.filter { self.dateFilter.matches($0.recvDate) } : fetched
                lastLoadFailed = false
                hasMore = !filterActive && fetched.count >= 20
            } catch {
                lastLoadFailed = true
                emptyLabel.text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            tableView.reloadData()
            updateEmptyState()
            updateFilterBar()
        }
    }

    private func loadNextPage() {
        guard !isLoading, hasMore else { return }
        isLoading = true
        page += 1
        spinner.startAnimating()
        let current = source
        let nextPage = page
        let context = OASession.shared.context
        guard let api = OASession.shared.api else {
            isLoading = false
            spinner.stopAnimating()
            return
        }
        Task {
            defer {
                isLoading = false
                spinner.stopAnimating()
            }
            do {
                let fetched = try await api.fetchDocuments(source: current, page: nextPage, rows: 20, context: context, keywords: self.keywords)
                if fetched.isEmpty {
                    hasMore = false
                } else {
                    items.append(contentsOf: fetched)
                    tableView.reloadData()
                }
            } catch {
                page -= 1
            }
        }
    }

    private func updateEmptyState() {
        let empty = items.isEmpty
        emptyView.isHidden = !empty
        if empty && !lastLoadFailed {
            emptyLabel.text = "暂无数据"
        }
        tableView.isHidden = empty
    }
}

extension DocListViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "DocCell", for: indexPath) as! DocCell
        cell.configure(with: items[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        Haptics.tap()
        let item = items[indexPath.row]
        guard let api = OASession.shared.api else { return }
        let detail = DocDetailViewController(api: api, item: item)
        navigationController?.pushViewController(detail, animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y
        let threshold = max(0, scrollView.contentSize.height - scrollView.bounds.height - 240)
        if offset > threshold {
            loadNextPage()
        }
    }
}

/// 公文列表单元格
final class DocCell: UITableViewCell {
    private let card = UIView()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let badgeView = UIView()
    private let badgeLabel = UILabel()
    private let attachIcon = UIImageView(image: UIImage(systemName: "paperclip"))

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(card)

        titleLabel.font = .systemFont(ofSize: 15, weight: .medium)
        titleLabel.textColor = Theme.text
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        metaLabel.font = .systemFont(ofSize: 12)
        metaLabel.textColor = Theme.textTertiary
        metaLabel.translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        badgeLabel.textColor = Theme.brand
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeView.backgroundColor = Theme.brand.withAlphaComponent(0.1)
        badgeView.layer.cornerRadius = 4
        badgeView.translatesAutoresizingMaskIntoConstraints = false
        badgeView.addSubview(badgeLabel)

        attachIcon.tintColor = Theme.textTertiary
        attachIcon.contentMode = .scaleAspectFit
        attachIcon.translatesAutoresizingMaskIntoConstraints = false
        attachIcon.widthAnchor.constraint(equalToConstant: 13).isActive = true
        attachIcon.heightAnchor.constraint(equalToConstant: 13).isActive = true

        let metaRow = UIStackView(arrangedSubviews: [badgeView, metaLabel, attachIcon])
        metaRow.axis = .horizontal
        metaRow.spacing = 6
        metaRow.alignment = .center
        metaRow.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(titleLabel)
        card.addSubview(metaRow)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),

            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),

            metaRow.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            metaRow.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            metaRow.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -14),
            metaRow.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),

            badgeLabel.leadingAnchor.constraint(equalTo: badgeView.leadingAnchor, constant: 5),
            badgeLabel.trailingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: -5),
            badgeLabel.topAnchor.constraint(equalTo: badgeView.topAnchor, constant: 1),
            badgeLabel.bottomAnchor.constraint(equalTo: badgeView.bottomAnchor, constant: -1),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with item: OADocItem) {
        titleLabel.text = item.title

        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        let dateText = item.recvDate.map { formatter.string(from: $0) } ?? ""
        metaLabel.text = [item.sender, dateText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        if item.isExternal {
            badgeLabel.text = "外部"
            badgeView.isHidden = false
        } else if item.attachCount > 0 {
            badgeLabel.text = "附件\(item.attachCount)"
            badgeView.isHidden = false
        } else {
            badgeView.isHidden = true
        }
        attachIcon.isHidden = item.attachCount == 0
    }
}


extension DocListViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let text = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        guard text != keywords else { return }
        keywords = text
        searchWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refresh()
        }
        searchWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }
}
