import Foundation

/// App 内下载升级包（IPA），完成后交给系统分享面板（可用 Esign / 轻松签 / 文件 App 打开）
final class UpdateDownloader: NSObject {
    static let shared = UpdateDownloader()

    private var session: URLSession!
    private var task: URLSessionDownloadTask?
    private var destination: URL?
    private var progressHandler: ((Double) -> Void)?
    private var continuation: CheckedContinuation<URL, Error>?

    private override init() {
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    func download(
        from url: URL,
        suggestedName: String,
        progress: @escaping (Double) -> Void
    ) async throws -> URL {
        cancel()

        let directory = try updatesDirectory()
        let safeName = suggestedName.replacingOccurrences(of: "/", with: "_")
        let destination = directory.appendingPathComponent(safeName.isEmpty ? "WenshanOA-update.ipa" : safeName)
        try? FileManager.default.removeItem(at: destination)

        self.destination = destination
        self.progressHandler = progress

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let task = self.session.downloadTask(with: url)
            self.task = task
            task.resume()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private func updatesDirectory() throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = documents.appendingPathComponent("Updates", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private func finish(_ result: Result<URL, Error>) {
        let continuation = self.continuation
        self.continuation = nil
        self.task = nil
        self.progressHandler = nil
        switch result {
        case .success(let url): continuation?.resume(returning: url)
        case .failure(let error): continuation?.resume(throwing: error)
        }
    }
}

extension UpdateDownloader: URLSessionDownloadDelegate {
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let value = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        let handler = progressHandler
        DispatchQueue.main.async { handler?(min(1, max(0, value))) }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let destination else {
            finish(.failure(NSError(domain: "OAUpdate", code: -1, userInfo: [NSLocalizedDescriptionKey: "保存路径无效"])))
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(destination))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled {
            finish(.failure(NSError(domain: "OAUpdate", code: -2, userInfo: [NSLocalizedDescriptionKey: "下载已取消"])))
        } else {
            finish(.failure(error))
        }
    }
}
