import Foundation

// MARK: - 模型

struct OADocItem: Identifiable, Hashable {
    let id: String
    let title: String
    let recvDate: Date?
    let sender: String?
    let attachCount: Int
    let fenLei: String?
    let formName: String?
    let state: String?

    var isExternal: Bool {
        fenLei == "1" || fenLei == "2" || (sender?.contains("外") ?? false)
    }
}

struct OAOpinion: Identifiable {
    let id: String
    let role: String
    let writer: String
    let opinion: String
    let date: Date?
}

struct OAAttachment: Identifiable {
    let id: String
    let name: String
    let fileId: String?
}

struct OADocDetail {
    var fields: [String: Any]
    var title: String { (fields["title"] as? String) ?? (fields["docTitle"] as? String) ?? "" }
    var sendDept: String { (fields["send_Dept"] as? String) ?? "" }
    var recvNo: String? { fields["recv_No"] as? String }
    var officeNumber: String? { fields["officeNumber"] as? String }
    var recvDate: Date? { OADocDetail.date(from: fields["recv_Date"]) }
    var sendDate: Date? { OADocDetail.date(from: fields["send_Date"]) }
    var attachCount: Int { Int((fields["attachCount"] as? String) ?? "") ?? 0 }
    var urgency: String? { fields["recv_Degree"] as? String }
    var secret: String? { fields["recv_Secret"] as? String }

    static func date(from value: Any?) -> Date? {
        if let number = value as? Int64, number > 0 { return Date(timeIntervalSince1970: Double(number) / 1000) }
        if let number = value as? Int, number > 0 { return Date(timeIntervalSince1970: Double(number) / 1000) }
        if let number = value as? Double, number > 0 { return Date(timeIntervalSince1970: number / 1000) }
        if let text = value as? String, let number = Double(text), number > 0 {
            return Date(timeIntervalSince1970: number / 1000)
        }
        return nil
    }
}

enum OADocCategory: String, CaseIterable {
    case shangji
    case qita
    case huiyi
    case xinxi
    case neibu
    case shenpi

    var title: String {
        switch self {
        case .shangji: return "上级来文"
        case .qita: return "其他来文"
        case .huiyi: return "会议通知"
        case .xinxi: return "信息"
        case .neibu: return "内部来文"
        case .shenpi: return "待审发文"
        }
    }

    var symbol: String {
        switch self {
        case .shangji: return "tray.and.arrow.down"
        case .qita: return "doc.text"
        case .huiyi: return "calendar"
        case .xinxi: return "envelope.open"
        case .neibu: return "building.2"
        case .shenpi: return "checkmark.seal"
        }
    }
}

enum OAAPIError: LocalizedError {
    case network(String)
    case server(String)
    case decode(String)

    var errorDescription: String? {
        switch self {
        case .network(let m): return m
        case .server(let m): return m
        case .decode(let m): return "数据解析失败：\(m)"
        }
    }
}

// MARK: - 客户端

/// 文山 OA 后端接口（全部经本地反向代理，便于走 SSH/SOCKS5）
final class OAAPI {
    let baseURL: URL
    private let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        configuration.httpCookieStorage = .shared
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = [
            "Accept": "application/json, text/javascript, */*; q=0.01",
            "Accept-Language": "zh-CN,zh;q=0.9",
            "X-Requested-With": "XMLHttpRequest",
            "_ck": "pc",
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) WenshanOA",
        ]
        self.session = URLSession(configuration: configuration)
    }

    /// 登录后建立会话（服务端会下发 _as_bsessionid）
    func establishSession(bsessionID: String) async throws {
        let url = baseURL.appendingPathComponent("/bsys/portal/\(bsessionID)/switch")
        _ = try? await session.data(from: url)
    }

    // MARK: 列表

    func fetchDocuments(category: OADocCategory, page: Int = 1, rows: Int = 20) async throws -> [OADocItem] {
        let path: String
        let form: String
        switch category {
        case .shangji:
            path = "/doc/recvDoc/queryWaitRecv"
            form = "fenlei=1&page=\(page - 1)&rows=\(rows)&type=isDb"
        case .qita:
            path = "/doc/recvDoc/queryWaitRecv"
            form = "fenlei=2&page=\(page - 1)&rows=\(rows)&type=isDb"
        case .huiyi:
            path = "/doc/recvDoc/queryWaitRecv"
            form = "fenlei=4&page=\(page - 1)&rows=\(rows)&type=isDb"
        case .xinxi:
            path = "/doc/recvDoc/queryWaitRecv"
            form = "fenlei=3&page=\(page - 1)&rows=\(rows)&type=isDb"
        case .neibu:
            path = "/doc/recvDoc/queryInnerWaitRecv"
            form = "fenlei=&page=\(page - 1)&rows=\(rows)&type=isDb"
        case .shenpi:
            path = "/doc/sendDoc/queryWaitAuditDoc"
            form = "page=\(page - 1)&rows=\(rows)"
        }
        let json = try await post(path: path, form: form)
        return parseDocumentList(json)
    }

    private func parseDocumentList(_ json: [String: Any]) -> [OADocItem] {
        let payload = json["data"]
        var rawRows: [[String: Any]] = []

        if let rows = payload as? [[String: Any]] {
            rawRows = rows
        } else if let wrapper = payload as? [String: Any], let text = wrapper["data"] as? String,
                  let data = text.data(using: .utf8),
                  let nested = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = nested["rows"] as? [[String: Any]] {
            rawRows = rows
        }

        return rawRows.compactMap { row in
            guard let id = (row["id"] as? String) ?? (row["ID"] as? String), !id.isEmpty else { return nil }
            let title = (row["title"] as? String) ?? (row["docTitle"] as? String) ?? "（无标题）"
            let date = OADocDetail.date(from: row["recvDate"] ?? row["sendDate"] ?? row["creatTime"])
            let sender = (row["createrName"] as? String) ?? (row["send_Dept"] as? String)
            let attach = Int((row["attachCount"] as? String) ?? (row["attachcount"] as? String) ?? "0") ?? 0
            return OADocItem(
                id: id,
                title: title,
                recvDate: date,
                sender: sender,
                attachCount: attach,
                fenLei: (row["fenLei"] as? String) ?? (row["fenlei"] as? String),
                formName: (row["formName"] as? String) ?? (row["formname"] as? String),
                state: row["state"] as? String
            )
        }
    }

    // MARK: 详情

    func fetchDetail(rowID: String) async throws -> OADocDetail {
        let json = try await post(path: "/doc/recvDoc/queryExecuteResult", form: "rowid=\(rowID)")
        guard let fields = json["data"] as? [String: Any] else {
            throw OAAPIError.decode("详情为空")
        }
        return OADocDetail(fields: fields)
    }

    func fetchOpinions(mainID: String) async throws -> [OAOpinion] {
        let json = try await post(path: "/doc/recvDoc/opinions", form: "mainId=\(mainID)")
        guard let rows = json["data"] as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            let text = ((row["opinion"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return OAOpinion(
                id: (row["id"] as? String) ?? UUID().uuidString,
                role: (row["role"] as? String) ?? "",
                writer: (row["wiriter"] as? String) ?? (row["writer"] as? String) ?? "",
                opinion: text,
                date: OADocDetail.date(from: row["finishdeDate"])
            )
        }
    }

    func fetchAttachments(rowID: String) async throws -> [OAAttachment] {
        let json = try await post(path: "/doc/attach/getAttach", form: "rowid=\(rowID)&type=1")
        guard let rows = json["data"] as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            let name = (row["fileName"] as? String) ?? (row["name"] as? String) ?? (row["attachName"] as? String)
            let identifier = (row["id"] as? String) ?? (row["fileId"] as? String)
            guard let name, let identifier else { return nil }
            return OAAttachment(id: identifier, name: name, fileId: (row["fileId"] as? String))
        }
    }

    /// 附件 / 正文下载地址
    func downloadURL(fileID: String) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent("/bsys/document/docDownloadAction"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "fileId", value: fileID)]
        return components?.url
    }

    // MARK: 请求

    private func post(path: String, form: String) async throws -> [String: Any] {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue(baseURL.absoluteString + "/bsys/portal/indexAction", forHTTPHeaderField: "Referer")
        request.httpBody = Data(form.utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw OAAPIError.network("网络不可达：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else {
            throw OAAPIError.network("非 HTTP 响应")
        }
        if http.statusCode >= 400 {
            throw OAAPIError.server("服务器返回 HTTP \(http.statusCode)")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let preview = String(data: data.prefix(80), encoding: .utf8) ?? ""
            throw OAAPIError.decode(preview.isEmpty ? "无法解析" : preview)
        }
        if let status = json["status"] as? String, status != "SUCCESS" {
            let message = (json["msg"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "请求失败"
            throw OAAPIError.server(message)
        }
        return json
    }
}
