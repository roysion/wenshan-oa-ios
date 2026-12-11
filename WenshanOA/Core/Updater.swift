import Foundation
import WebKit

/// 版本信息与自动升级检查
/// 说明：自签安装的 App 无法静默自安装，这里检测到新版本后引导下载安装包（仍用原签名工具重签）
enum Updater {
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    static var build: Int {
        Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0") ?? 0
    }

    static var versionText: String {
        "v\(version) (\(build))"
    }

    struct Release {
        let tag: String
        let buildNumber: Int
        let pageURL: URL?
        let downloadURL: URL?
    }

    enum UpdateError: LocalizedError {
        case network(String)
        case parse

        var errorDescription: String? {
            switch self {
            case .network(let message): return "检查更新失败：\(message)"
            case .parse: return "检查更新失败：返回格式异常"
            }
        }
    }

    /// 读取 GitHub Releases 的最新一条
    static func checkLatest() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/roysion/wenshan-oa-ios/releases")!)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw UpdateError.network(error.localizedDescription)
        }
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = list.first,
              let tag = first["tag_name"] as? String else {
            throw UpdateError.parse
        }
        let assets = (first["assets"] as? [[String: Any]]) ?? []
        let ipa = assets.first { ($0["name"] as? String)?.hasSuffix(".ipa") == true }
        let pageURL = (first["html_url"] as? String).flatMap(URL.init(string:))
        let downloadURL = (ipa?["browser_download_url"] as? String).flatMap(URL.init(string:))
        let number = Int(tag.replacingOccurrences(of: "build-", with: "")) ?? 0
        return Release(tag: tag, buildNumber: number, pageURL: pageURL, downloadURL: downloadURL)
    }

    static func isNewer(_ release: Release) -> Bool {
        release.buildNumber > build
    }
}

/// 缓存清理：只清无用缓存，保留账号、密码、服务器配置
enum CacheCleaner {
    static func sizeText() -> String {
        let bytes = cacheSize()
        if bytes <= 0 { return "无缓存" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func cacheSize() -> Int64 {
        var total: Int64 = Int64(URLCache.shared.currentDiskUsage) + Int64(URLCache.shared.currentMemoryUsage)
        total += directorySize(FileManager.default.temporaryDirectory.appendingPathComponent("oa-downloads", isDirectory: true))
        return total
    }

    private static func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    static func clear() async {
        URLCache.shared.removeAllCachedResponses()
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("oa-downloads", isDirectory: true))
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory)

        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }
}
