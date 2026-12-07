import Foundation

/// 附件下载落地目录（Documents/Attachments），在「文件」App 里可见（需要 UIFileSharingEnabled 时会展示）
enum DownloadsStorage {
    static var directoryURL: URL? {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return documents.appendingPathComponent("Attachments", isDirectory: true)
    }

    static func ensureDirectory() {
        guard let url = directoryURL else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}
