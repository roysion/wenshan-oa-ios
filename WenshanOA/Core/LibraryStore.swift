import Foundation

/// 最近浏览 + 本地星标（都在本机，不上传）
final class LibraryStore {
    static let shared = LibraryStore()

    private let recentKey = "oa.library.recent"
    private let starKey = "oa.library.stars"
    private let maxRecent = 60

    private(set) var recent: [OADocItem] = []
    private(set) var stars: [OADocItem] = []

    private init() {
        recent = Self.load(recentKey)
        stars = Self.load(starKey)
    }

    func record(_ item: OADocItem) {
        recent.removeAll { $0.id == item.id }
        recent.insert(item, at: 0)
        if recent.count > maxRecent {
            recent = Array(recent.prefix(maxRecent))
        }
        persist(recent, recentKey)
    }

    func isStarred(_ id: String) -> Bool {
        stars.contains { $0.id == id }
    }

    @discardableResult
    func toggleStar(_ item: OADocItem) -> Bool {
        if let index = stars.firstIndex(where: { $0.id == item.id }) {
            stars.remove(at: index)
            persist(stars, starKey)
            return false
        }
        stars.insert(item, at: 0)
        persist(stars, starKey)
        return true
    }

    func removeStar(_ id: String) {
        stars.removeAll { $0.id == id }
        persist(stars, starKey)
    }

    func clearRecent() {
        recent = []
        persist(recent, recentKey)
    }

    private func persist(_ items: [OADocItem], _ key: String) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private static func load(_ key: String) -> [OADocItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([OADocItem].self, from: data) else { return [] }
        return items
    }
}
