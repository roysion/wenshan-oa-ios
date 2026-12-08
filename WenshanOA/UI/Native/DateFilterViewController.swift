import UIKit

/// 日期筛选面板：年份 / 月份 / 自定义区间
final class DateFilterViewController: UIViewController {
    var onApply: ((DateFilter) -> Void)?
    var onReset: (() -> Void)?

    private var filter: DateFilter
    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    private var yearButtons: [UIButton] = []
    private var monthButtons: [UIButton] = []
    private let startPicker = UIDatePicker()
    private let endPicker = UIDatePicker()
    private let customSwitch = UISwitch()
    private var customContainer = UIStackView()

    init(filter: DateFilter) {
        self.filter = filter
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        title = "筛选"
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "重置", style: .plain, target: self, action: #selector(didTapReset))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "应用", style: .done, target: self, action: #selector(didTapApply))
        buildUI()
    }

    private func buildUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        stack.axis = .vertical
        stack.spacing = 18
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

        stack.addArrangedSubview(sectionTitle("年份"))
        let currentYear = Calendar.current.component(.year, from: Date())
        var yearChips: [UIButton] = [makeChip("不限", selected: filter.year == nil, tag: 0)]
        for year in stride(from: currentYear, through: currentYear - 7, by: -1) {
            yearChips.append(makeChip("\(year)", selected: filter.year == year, tag: year))
        }
        yearButtons = yearChips
        stack.addArrangedSubview(chipGrid(yearChips, columns: 4))

        stack.addArrangedSubview(sectionTitle("月份"))
        var monthChips: [UIButton] = [makeChip("不限", selected: filter.month == nil, tag: 0)]
        for month in 1...12 {
            monthChips.append(makeChip("\(month)月", selected: filter.month == month, tag: month))
        }
        monthButtons = monthChips
        stack.addArrangedSubview(chipGrid(monthChips, columns: 4))

        stack.addArrangedSubview(sectionTitle("自定义日期区间"))
        let switchRow = UIStackView(arrangedSubviews: [makeLabel("使用自定义区间"), UIView(), customSwitch])
        switchRow.axis = .horizontal
        switchRow.alignment = .center
        customSwitch.onTintColor = Theme.brand
        customSwitch.isOn = filter.customStart != nil || filter.customEnd != nil
        customSwitch.addTarget(self, action: #selector(didToggleCustom), for: .valueChanged)
        stack.addArrangedSubview(switchRow)

        for picker in [startPicker, endPicker] {
            picker.datePickerMode = .date
            picker.preferredDatePickerStyle = .compact
            picker.maximumDate = Date()
        }
        startPicker.date = filter.customStart ?? Date()
        endPicker.date = filter.customEnd ?? Date()

        customContainer = UIStackView(arrangedSubviews: [
            labeledRow("开始", startPicker),
            labeledRow("结束", endPicker),
        ])
        customContainer.axis = .vertical
        customContainer.spacing = 10
        customContainer.isHidden = !customSwitch.isOn
        stack.addArrangedSubview(customContainer)
    }

    private func sectionTitle(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = Theme.textSecondary
        return label
    }

    private func makeLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 15)
        label.textColor = Theme.text
        return label
    }

    private func labeledRow(_ title: String, _ picker: UIDatePicker) -> UIView {
        let label = makeLabel(title)
        label.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [label, UIView(), picker])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        return row
    }

    private func makeChip(_ title: String, selected: Bool, tag: Int) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        configuration.background.cornerRadius = 8
        configuration.background.backgroundColor = selected ? Theme.brand : Theme.card
        configuration.baseForegroundColor = selected ? .white : Theme.text
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.systemFont(ofSize: 13)
            return outgoing
        }
        let button = UIButton(configuration: configuration)
        button.tag = tag
        return button
    }

    private func chipGrid(_ chips: [UIButton], columns: Int) -> UIStackView {
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 8
        var index = 0
        while index < chips.count {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.spacing = 8
            rowStack.distribution = .fillEqually
            for _ in 0..<columns {
                if index < chips.count {
                    rowStack.addArrangedSubview(chips[index])
                    index += 1
                } else {
                    rowStack.addArrangedSubview(UIView())
                }
            }
            rows.addArrangedSubview(rowStack)
        }
        chips.forEach { chip in
            chip.addTarget(self, action: chip.tag == 0 ? #selector(didTapAnyReset(_:)) : #selector(didTapChip(_:)), for: .touchUpInside)
        }
        return rows
    }

    @objc private func didTapChip(_ sender: UIButton) {
        let isYear = yearButtons.contains(sender)
        if isYear {
            filter.year = sender.tag
            refreshChips(yearButtons, selectedTag: sender.tag)
            if filter.year == nil { filter.month = nil; refreshChips(monthButtons, selectedTag: 0) }
        } else {
            filter.month = sender.tag
            refreshChips(monthButtons, selectedTag: sender.tag)
        }
        Haptics.select()
    }

    @objc private func didTapAnyReset(_ sender: UIButton) {
        if yearButtons.contains(sender) {
            filter.year = nil
            refreshChips(yearButtons, selectedTag: 0)
        } else {
            filter.month = nil
            refreshChips(monthButtons, selectedTag: 0)
        }
        Haptics.select()
    }

    private func refreshChips(_ chips: [UIButton], selectedTag: Int) {
        for chip in chips {
            let selected = chip.tag == selectedTag
            var configuration = chip.configuration
            configuration?.background.backgroundColor = selected ? Theme.brand : Theme.card
            configuration?.baseForegroundColor = selected ? .white : Theme.text
            chip.configuration = configuration
        }
    }

    @objc private func didToggleCustom() {
        customContainer.isHidden = !customSwitch.isOn
    }

    @objc private func didTapReset() {
        filter = DateFilter()
        onReset?()
        dismiss(animated: true)
    }

    @objc private func didTapApply() {
        if customSwitch.isOn {
            filter.customStart = startPicker.date
            filter.customEnd = endPicker.date
            filter.year = nil
            filter.month = nil
        } else {
            filter.customStart = nil
            filter.customEnd = nil
        }
        onApply?(filter)
        dismiss(animated: true)
    }
}
