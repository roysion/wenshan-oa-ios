import Foundation

/// 全局会话：原生接口客户端 + 当前用户上下文
final class OASession {
    static let shared = OASession()

    private(set) var api: OAAPI?
    private(set) var context = OAContext()
    private(set) var contextLoaded = false

    private init() {}

    func configure(baseURL: URL) {
        api = OAAPI(baseURL: baseURL)
    }

    func update(context newContext: OAContext) {
        context = newContext
        contextLoaded = true
        NotificationCenter.default.post(name: .oaContextLoaded, object: nil)
    }

    func loadContextIfNeeded() {
        guard let api, !contextLoaded else { return }
        Task {
            if let context = try? await api.fetchContext() {
                await MainActor.run { self.update(context: context) }
            }
        }
    }
}

extension Notification.Name {
    static let oaContextLoaded = Notification.Name("oa.context.loaded")
}
