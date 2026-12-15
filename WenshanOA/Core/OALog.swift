import Foundation

/// 轻量运行日志：写入 UserDefaults 环形缓冲，可在「诊断信息」里查看/复制
enum OALog {
    private static let key = "oa.debugLog"
    private static let limit = 120
    private static let queue = DispatchQueue(label: "oa.log")

    static func log(_ message: String) {
        queue.async {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss"
            let line = "\(formatter.string(from: Date())) \(message)"
            var lines = UserDefaults.standard.stringArray(forKey: key) ?? []
            lines.append(line)
            if lines.count > limit {
                lines = Array(lines.suffix(limit))
            }
            UserDefaults.standard.set(lines, forKey: key)
        }
    }

    static func recent(_ count: Int = 40) -> String {
        let lines = UserDefaults.standard.stringArray(forKey: key) ?? []
        return Array(lines.suffix(count)).joined(separator: "\n")
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
