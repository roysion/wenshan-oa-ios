import Foundation

/// 日期筛选条件（年份 / 月份 / 自定义区间）
struct DateFilter: Equatable {
    var year: Int?
    var month: Int?
    var customStart: Date?
    var customEnd: Date?

    var isActive: Bool {
        year != nil || month != nil || customStart != nil || customEnd != nil
    }

    /// 解析出的最终区间
    var range: (start: Date, end: Date)? {
        let calendar = Calendar.current
        if let customStart, let customEnd {
            return (calendar.startOfDay(for: customStart), calendar.endOfDay(for: customEnd))
        }
        if let year {
            var components = DateComponents()
            components.year = year
            components.month = month ?? 1
            components.day = 1
            guard let start = calendar.date(from: components) else { return nil }
            let endBase: Date
            if let month {
                endBase = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start) ?? start
            } else {
                endBase = calendar.date(byAdding: DateComponents(year: 1, day: -1), to: start) ?? start
            }
            return (calendar.startOfDay(for: start), calendar.endOfDay(for: endBase))
        }
        if let month {
            let currentYear = calendar.component(.year, from: Date())
            var components = DateComponents()
            components.year = currentYear
            components.month = month
            components.day = 1
            guard let start = calendar.date(from: components) else { return nil }
            let end = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start) ?? start
            return (calendar.startOfDay(for: start), calendar.endOfDay(for: end))
        }
        return nil
    }

    func matches(_ date: Date?) -> Bool {
        guard let range else { return true }
        guard let date else { return false }
        return date >= range.start && date <= range.end
    }

    var summary: String {
        if customStart != nil || customEnd != nil {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let startText = customStart.map { formatter.string(from: $0) } ?? "不限"
            let endText = customEnd.map { formatter.string(from: $0) } ?? "不限"
            return "\(startText) ~ \(endText)"
        }
        var parts: [String] = []
        if let year { parts.append("\(year)年") }
        if let month { parts.append("\(month)月") }
        return parts.isEmpty ? "不限" : parts.joined()
    }
}

extension Calendar {
    func endOfDay(for date: Date) -> Date {
        let start = startOfDay(for: date)
        return self.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? date
    }
}
