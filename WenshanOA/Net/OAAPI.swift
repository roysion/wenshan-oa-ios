import Foundation

// MARK: - 模型

struct OADocItem: Identifiable, Hashable, Codable {
    let id: String
    let mainId: String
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
    let size: Int
    let isMainDocument: Bool

    var sizeText: String {
        guard size > 0 else { return "" }
        if size >= 1024 * 1024 {
            return String(format: "%.1f MB", Double(size) / 1024 / 1024)
        }
        return String(format: "%.0f KB", Double(size) / 1024)
    }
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

    func fetchDocuments(source: OAListSource, page: Int = 1, rows: Int = 20, context: OAContext, keywords: String = "") async throws -> [OADocItem] {
        let request = source.request(page: page, rows: rows, context: context, keywords: keywords)
        let json = try await post(path: request.path, form: request.form)
        return parseDocumentList(json)
    }

    /// 门户首页按分类取前 N 条
    func fetchDocuments(category: OADocCategory, page: Int = 1, rows: Int = 5, context: OAContext = OAContext()) async throws -> [OADocItem] {
        let source: OAListSource
        switch category {
        case .shangji: source = .waitRecv(fenlei: "1")
        case .qita: source = .waitRecv(fenlei: "2")
        case .huiyi: source = .waitRecv(fenlei: "4")
        case .xinxi: source = .waitRecv(fenlei: "3")
        case .neibu: source = .innerWait
        case .shenpi: source = .waitAuditDoc
        }
        return try await fetchDocuments(source: source, page: page, rows: rows, context: context)
    }

    /// 从门户首页 HTML 里解析 as.context（登录后调用一次）
    func fetchContext() async throws -> OAContext {
        let url = baseURL.appendingPathComponent("/bsys/portal/indexAction")
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, _) = try await session.data(for: request)
        guard let html = String(data: data, encoding: .utf8),
              let range = html.range(of: "as.context = ") else {
            throw OAAPIError.decode("未找到用户上下文")
        }
        let tail = html[range.upperBound...]
        guard let end = tail.firstIndex(of: ";") else {
            throw OAAPIError.decode("上下文格式异常")
        }
        let jsonText = String(tail[tail.startIndex..<end])
        guard let jsonData = jsonText.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw OAAPIError.decode("上下文解析失败")
        }
        var context = OAContext()
        context.personID = (dict["currentPersonID"] as? String) ?? ""
        context.ognID = (dict["currentOgnID"] as? String) ?? ""
        context.personCode = (dict["currentPersonCode"] as? String) ?? ""
        context.userName = (dict["currentPersonName"] as? String) ?? (dict["username"] as? String) ?? ""
        context.orgName = (dict["currentOrgFullName"] as? String)
            ?? (dict["currentOrgName"] as? String)
            ?? ""
        context.ognName = (dict["currentOgnName"] as? String)
            ?? (dict["currentOrgName"] as? String)
            ?? ""
        context.deptName = (dict["currentDeptName"] as? String) ?? ""
        return context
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
            let dateValue = row["recvDate"] ?? row["sendDate"] ?? row["srecvDate"]
                ?? row["recv_Date"] ?? row["send_Date"] ?? row["finishDate"] ?? row["creatTime"]
            let date = OADocDetail.date(from: dateValue)
            let sender = (row["createrName"] as? String)
                ?? (row["sendDept"] as? String)
                ?? (row["send_Dept"] as? String)
                ?? (row["creater"] as? String)
            let attach = Int((row["attachCount"] as? String) ?? (row["attachcount"] as? String) ?? "0") ?? 0
            return OADocItem(
                id: id,
                mainId: (row["mainId"] as? String) ?? (row["mainid"] as? String) ?? id,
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

    func fetchDetail(item: OADocItem) async throws -> OADocDetail {
        var lastError: Error?
        for candidate in [item.id, item.mainId] where !candidate.isEmpty {
            do {
                let json = try await post(path: "/doc/recvDoc/queryExecuteResult", form: "rowid=\(candidate)")
                if let fields = json["data"] as? [String: Any], !fields.isEmpty {
                    return OADocDetail(fields: fields)
                }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? OAAPIError.server("当前数据不存在")
    }

    func fetchOpinions(item: OADocItem) async throws -> [OAOpinion] {
        for candidate in [item.id, item.mainId] where !candidate.isEmpty {
            if let opinions = try? await opinions(mainID: candidate), !opinions.isEmpty {
                return opinions
            }
        }
        return []
    }

    private func opinions(mainID: String) async throws -> [OAOpinion] {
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

    func fetchAttachments(item: OADocItem) async throws -> [OAAttachment] {
        try await fetchAttachList(ids: [item.id, item.mainId], type: "1", isMain: false)
    }

    /// 正式文件（正文）：getAttach 的 type=0
    func fetchMainDocument(item: OADocItem) async throws -> OAAttachment? {
        try await fetchAttachList(ids: [item.id, item.mainId], type: "0", isMain: true).first
    }

    private func fetchAttachList(ids: [String], type: String, isMain: Bool) async throws -> [OAAttachment] {
        for rowID in ids where !rowID.isEmpty {
            let json = try await post(path: "/doc/attach/getAttach", form: "rowid=\(rowID)&type=\(type)")
            guard let rows = json["data"] as? [[String: Any]], !rows.isEmpty else { continue }
            let parsed = rows.compactMap { row -> OAAttachment? in
                let name = (row["sourceFile"] as? String)
                    ?? (row["fileName"] as? String)
                    ?? (row["name"] as? String)
                guard let name, !name.isEmpty else { return nil }
                let identifier = (row["id"] as? String) ?? (row["fileId"] as? String) ?? UUID().uuidString
                let fileID = row["fileId"] as? String
                let size = Int((row["fileSize"] as? String) ?? "") ?? (row["fileSize"] as? Int) ?? 0
                return OAAttachment(id: identifier, name: name, fileId: fileID, size: size, isMainDocument: isMain)
            }
            if !parsed.isEmpty { return parsed }
        }
        return []
    }

    /// 数量统计（待阅等列表用；最多取 99 条用于显示 “99+”）
    func fetchCount(source: OAListSource, context: OAContext, limit: Int = 99) async -> Int {
        do {
            let items = try await fetchDocuments(source: source, page: 1, rows: limit, context: context)
            return items.count
        } catch {
            return 0
        }
    }

    /// 下载文件到本地临时目录，返回可预览的文件 URL
    func downloadFile(attachment: OAAttachment) async throws -> URL {
        guard let fileID = attachment.fileId, let url = downloadURL(fileID: fileID) else {
            throw OAAPIError.server("该文件缺少下载标识")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw OAAPIError.server("下载失败（HTTP \(http.statusCode)）")
        }
        guard !data.isEmpty else {
            throw OAAPIError.server("下载内容为空")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("oa-downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safeName = attachment.name.replacingOccurrences(of: "/", with: "_")
        var destination = directory.appendingPathComponent(safeName)
        if destination.pathExtension.isEmpty {
            destination = destination.appendingPathExtension(suggestedExtension(from: response, data: data))
        }
        try data.write(to: destination, options: .atomic)
        return destination
    }

    private func suggestedExtension(from response: URLResponse, data: Data) -> String {
        if let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition"),
           let namePart = disposition.components(separatedBy: "filename=").last,
           let decoded = namePart.removingPercentEncoding,
           let dot = decoded.lastIndex(of: ".") {
            return String(decoded[decoded.index(after: dot)...]).lowercased()
        }
        if data.starts(with: [0x25, 0x50, 0x44, 0x46]) { return "pdf" }
        if data.starts(with: [0x50, 0x4B]) { return "docx" }
        return "dat"
    }

    /// 附件 / 正文下载地址
    func downloadURL(fileID: String) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent("/bsys/document/docDownloadAction"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "fileId", value: fileID)]
        return components?.url
    }

    // MARK: 通讯录

    func fetchOrgRoot() async throws -> [OAOrgNode] {
        let data = try await postRaw(path: "/bsys/org/tree/root", form: "")
        return decodeNodes(data)
    }

    func fetchOrgChildren(orgID: String) async throws -> [OAOrgNode] {
        let form = "id=\(orgID)&orgKind=" + OAListSource.percentEncode("org;ogn;dpt;pos;psm")
        let data = try await postRaw(path: "/bsys/org/tree/parent", form: form)
        return decodeNodes(data)
    }

    private func decodeNodes(_ data: Data) -> [OAOrgNode] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else { return [] }
        let filtered = rows.filter { ($0["name"] as? String)?.isEmpty == false }
        guard let encoded = try? JSONSerialization.data(withJSONObject: filtered) else { return [] }
        return (try? JSONDecoder().decode([OAOrgNode].self, from: encoded)) ?? []
    }

    func fetchPerson(personID: String) async throws -> OAPerson {
        let data = try await postRaw(path: "/bsys/org/psn/queryPsnById", form: "psnID=\(personID)")
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dict = json["data"] as? [String: Any] else {
            throw OAAPIError.decode("人员信息为空")
        }
        return OAPerson(
            id: (dict["id"] as? String) ?? "",
            name: (dict["personName"] as? String) ?? "",
            code: (dict["personCode"] as? String) ?? "",
            phone: (dict["mobilePhoneNum"] as? String) ?? "",
            email: (dict["mail"] as? String) ?? "",
            sex: (dict["sex"] as? String) ?? "",
            mobile2: (dict["officePhoneNum"] as? String) ?? ""
        )
    }

    // MARK: 请求

    /// 弱网重试：网络错误 / 5xx 最多重试 2 次（0.6s、1.5s 退避）
    private func postRaw(path: String, form: String) async throws -> Data {
        var lastError: Error = OAAPIError.network("请求失败")
        for attempt in 0..<3 {
            var request = URLRequest(url: baseURL.appendingPathComponent(path))
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.setValue(baseURL.absoluteString + "/bsys/portal/indexAction", forHTTPHeaderField: "Referer")
            request.httpBody = Data(form.utf8)
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw OAAPIError.network("非 HTTP 响应")
                }
                if http.statusCode >= 500 {
                    throw OAAPIError.network("服务器繁忙（HTTP \(http.statusCode)）")
                }
                if http.statusCode >= 400 {
                    throw OAAPIError.server("服务器返回 HTTP \(http.statusCode)")
                }
                return data
            } catch {
                lastError = (error as? OAAPIError) ?? OAAPIError.network("网络不可达：\(error.localizedDescription)")
                if attempt < 2 {
                    let delay: UInt64 = attempt == 0 ? 600_000_000 : 1_500_000_000
                    try? await Task.sleep(nanoseconds: delay)
                }
            }
        }
        throw lastError
    }

    private func post(path: String, form: String) async throws -> [String: Any] {
        let data = try await postRaw(path: path, form: form)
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


// MARK: - 用户上下文（登录后从门户首页内联的 as.context 解析）

struct OAContext: Codable {
    var personID: String = ""
    var ognID: String = ""
    var personCode: String = ""
    var userName: String = ""
    /// 完整路径，如 /西畴县/西畴县政府各部门/西畴县教育体育局/办公室
    var orgName: String = ""
    /// 机构简称，如 西畴县教育体育局
    var ognName: String = ""
    /// 部门名，如 办公室
    var deptName: String = ""

    /// 用于界面展示的单位名：优先「机构 · 部门」
    var displayOrgName: String {
        let parts = [ognName, deptName].filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        if !orgName.isEmpty {
            // 兜底：从完整路径里取最后两级
            let segments = orgName.split(separator: "/").map(String.init)
            return segments.suffix(2).joined(separator: " · ")
        }
        return ""
    }
}

// MARK: - 收文管理的各个列表来源

enum OAListSource: Hashable {
    case waitRecv(fenlei: String)
    case readedRecv(fenlei: String)
    case innerWait
    case innerReaded
    case unitSend
    case registeredRecv
    case deletedRecv
    case historyRegistered(year: String)
    case remindDoc
    case leaderRemind
    case waitAuditDoc

    var title: String {
        switch self {
        case .waitRecv(let f): return "待阅" + OAListSource.fenleiName(f)
        case .readedRecv(let f): return "已阅" + OAListSource.fenleiName(f)
        case .innerWait: return "待阅内部来文"
        case .innerReaded: return "已阅内部来文"
        case .unitSend: return "各单位来文"
        case .registeredRecv: return "已登记来文"
        case .deletedRecv: return "删除收文"
        case .historyRegistered(let year): return "历史已登记（\(year)年）"
        case .remindDoc: return "提醒"
        case .leaderRemind: return "领导批示提醒"
        case .waitAuditDoc: return "待审发文"
        }
    }

    private static func fenleiName(_ fenlei: String) -> String {
        switch fenlei {
        case "1": return "上级来文"
        case "2": return "其他来文"
        case "4": return "会议通知"
        case "3": return "信息"
        default: return "公文"
        }
    }

    func request(page: Int, rows: Int, context: OAContext, keywords: String = "") -> (path: String, form: String) {
        let paging = "totalCount=-1&page=\(page)&rows=\(rows)&foreignCondition={}"
        let keyword = OAListSource.percentEncode(keywords)
        switch self {
        case .waitRecv(let fenlei):
            return ("/doc/recvDoc/queryWaitRecv", "fenlei=\(fenlei)&keywords=\(keyword)&page=\(page - 1)&rows=\(rows)&type=isDb")
        case .readedRecv(let fenlei):
            return ("/doc/recvDoc/queryReadedRecv", "fenlei=\(fenlei)&keywords=\(keyword)&page=\(page - 1)&rows=\(rows)&type=isDb")
        case .innerWait:
            return ("/doc/recvDoc/queryInnerWaitRecv", "fenlei=&keywords=\(keyword)&page=\(page - 1)&rows=\(rows)&type=isDb")
        case .innerReaded:
            return ("/doc/recvDoc/queryInnerReadedRecv", "fenlei=&keywords=\(keyword)&page=\(page - 1)&rows=\(rows)&type=isDb")
        case .unitSend:
            return ("/doc/recvDoc/queryUnitSend", "where={}&keywords=\(keyword)&\(paging)")
        case .registeredRecv:
            let whereJSON = "{\"orgCode\":\"\(context.ognID)\",\"state\":\"yes\"}"
            return ("/doc/recvDoc/queryRegisteredRecv", "isGd=yes&keywords=\(keyword)&where=" + OAListSource.percentEncode(whereJSON) + "&" + paging)
        case .deletedRecv:
            let year = Calendar.current.component(.year, from: Date())
            return ("/doc/recvDoc/queryDelDoc", "where=%7B%7D&keywords=\(keyword)&start=\(year)-01-01&end=\(year)-12-31&" + paging)
        case .historyRegistered(let year):
            let whereJSON = "{\"orgCode\":\"\(context.ognID)\",\"state\":\"yes\",\"yearStr\":\"\(year)\"}"
            return ("/doc/recvDoc/history/queryRegisteredRecv", "year=\(year)&isGd=yes&keywords=&where=" + OAListSource.percentEncode(whereJSON) + "&" + paging)
        case .remindDoc:
            return ("/doc/recvDoc/queryRemindDoc", "keywords=\(keyword)&page=\(page - 1)&rows=\(rows)")
        case .leaderRemind:
            return ("/doc/recvDoc/leanderDoYes", "where=%7B%7D&keywords=\(keyword)&startTime=&endTime=&" + paging)
        case .waitAuditDoc:
            return ("/doc/sendDoc/queryWaitAuditDoc", "keywords=\(keyword)&page=\(page - 1)&rows=\(rows)")
        }
    }

    static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}


// MARK: - 通讯录

struct OAOrgNode: Identifiable, Decodable {
    let id: String
    let name: String
    let kind: String
    let personId: String?
    let isParent: Bool

    var isPerson: Bool { kind == "psm" || (personId != nil && !(personId ?? "").isEmpty) }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, personId, isParent
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? container.decode(String.self, forKey: .name)) ?? ""
        kind = (try? container.decode(String.self, forKey: .kind)) ?? ""
        personId = try? container.decode(String.self, forKey: .personId)
        let parent = (try? container.decode(String.self, forKey: .isParent)) ?? ""
        isParent = parent == "true" || (try? container.decode(Bool.self, forKey: .isParent)) == true
    }
}

struct OAPerson {
    let id: String
    let name: String
    let code: String
    let phone: String
    let email: String
    let sex: String
    let mobile2: String
}
