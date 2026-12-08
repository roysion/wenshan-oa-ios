import Foundation
import UserNotifications

/// 本地通知与角标：前台定时轮询待阅数量，增加时发本地通知
@MainActor
final class OAAlertCenter {
    static let shared = OAAlertCenter()

    private var timer: Timer?
    private var lastTotal = -1
    private weak var api: OAAPI?
    private var context = OAContext()
    private var permissionRequested = false

    private let sources: [OAListSource] = [
        .waitRecv(fenlei: "1"), .waitRecv(fenlei: "2"),
        .waitRecv(fenlei: "4"), .waitRecv(fenlei: "3"), .innerWait,
    ]

    func requestPermissionIfNeeded() {
        guard !permissionRequested else { return }
        permissionRequested = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
    }

    func start(api: OAAPI, context: OAContext) {
        self.api = api
        self.context = context
        requestPermissionIfNeeded()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.poll() }
        }
        Task { @MainActor in await poll() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refreshNow() {
        Task { @MainActor in await poll() }
    }

    private func poll() async {
        guard let api else { return }
        var total = 0
        for source in sources {
            total += await api.fetchCount(source: source, context: context, limit: 50)
        }
        setBadge(total)
        if lastTotal >= 0 && total > lastTotal {
            notifyNew(count: total - lastTotal)
        }
        lastTotal = total
    }

    private func setBadge(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(max(0, count)) { _ in }
    }

    private func notifyNew(count: Int) {
        guard count > 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = "新的待阅公文"
        content.body = "有 \(count) 条新的公文等待阅办"
        content.sound = .default
        content.badge = NSNumber(value: max(0, (lastTotal < 0 ? 0 : lastTotal) + count))
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}
