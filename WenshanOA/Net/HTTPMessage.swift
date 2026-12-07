import Foundation
import NIOCore

struct HTTPHeaderField {
    var name: String
    var value: String
}

/// 极简 HTTP/1.x 报文头解析与改写。
/// 只处理报文头，正文原样透传。
struct HTTPMessageHead {
    enum Kind {
        case request(method: String, target: String, version: String)
        case response(version: String, status: String, reason: String)
    }

    var kind: Kind
    var headers: [HTTPHeaderField]

    func firstValue(of name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    mutating func removeHeaders(_ names: [String]) {
        let lowered = Set(names.map { $0.lowercased() })
        headers.removeAll { lowered.contains($0.name.lowercased()) }
    }

    mutating func setHeader(_ name: String, _ value: String) {
        removeHeaders([name])
        headers.append(HTTPHeaderField(name: name, value: value))
    }

    func serialized(startLine: String) -> String {
        var lines = [startLine]
        for header in headers {
            lines.append("\(header.name): \(header.value)")
        }
        return lines.joined(separator: "\r\n") + "\r\n\r\n"
    }
}

enum HTTPHeadParser {
    /// 返回报文头结束位置（含空行）与解析后的头
    static func split(_ buffer: inout ByteBuffer) -> (head: HTTPMessageHead, bytes: Int)? {
        guard let end = findHeaderEnd(buffer) else { return nil }
        guard let text = buffer.readString(length: end) else { return nil }
        guard let head = parse(text) else { return nil }
        return (head, end)
    }

    static func findHeaderEnd(_ buffer: ByteBuffer) -> Int? {
        guard let data = buffer.getBytes(at: buffer.readerIndex, length: buffer.readableBytes) else { return nil }
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return nil }
        var index = 0
        while index + 3 < bytes.count {
            if bytes[index] == 13, bytes[index + 1] == 10, bytes[index + 2] == 13, bytes[index + 3] == 10 {
                return index + 4
            }
            index += 1
        }
        return nil
    }

    static func parse(_ text: String) -> HTTPMessageHead? {
        let lines = text.components(separatedBy: "\r\n")
        guard let first = lines.first, !first.isEmpty else { return nil }

        var kind: HTTPMessageHead.Kind
        if first.hasPrefix("HTTP/") {
            let parts = first.components(separatedBy: " ")
            guard parts.count >= 2 else { return nil }
            kind = .response(
                version: parts[0],
                status: parts[1],
                reason: parts.count > 2 ? parts[2...].joined(separator: " ") : ""
            )
        } else {
            let parts = first.components(separatedBy: " ")
            guard parts.count == 3 else { return nil }
            kind = .request(method: parts[0], target: parts[1], version: parts[2])
        }

        var headers: [HTTPHeaderField] = []
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[line.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                headers.append(HTTPHeaderField(name: name, value: value))
            }
        }

        return HTTPMessageHead(kind: kind, headers: headers)
    }
}

extension HTTPMessageHead {
    /// 客户端 → 源站：绝对 URL 转 origin-form，Host 改写，强制短连接并去掉压缩协商
    mutating func rewriteForOrigin(_ authority: String) {
        if case .request(let method, let target, let version) = kind {
            var newTarget = target
            if let url = URL(string: target), url.scheme != nil, url.host != nil {
                var path = url.path.isEmpty ? "/" : url.path
                if let query = url.query, !query.isEmpty {
                    path += "?" + query
                }
                newTarget = path
            }
            kind = .request(method: method, target: newTarget, version: version)
        }
        removeHeaders([
            "Accept-Encoding", "Connection", "Keep-Alive", "Proxy-Connection",
            "Upgrade", "TE", "Trailer",
        ])
        setHeader("Host", authority)
        setHeader("Connection", "close")
    }

    /// 源站 → 客户端：Location 指回本地，去掉 Cookie 的 Domain 属性，强制短连接
    mutating func rewriteForLocal(originAuthority: String, localBase: String) {
        let originPrefix = "http://" + originAuthority
        let httpsPrefix = "https://" + originAuthority

        if let location = firstValue(of: "Location") {
            var newValue = location
            if location.hasPrefix(originPrefix) {
                newValue = localBase + String(location.dropFirst(originPrefix.count))
            } else if location.hasPrefix(httpsPrefix) {
                newValue = localBase + String(location.dropFirst(httpsPrefix.count))
            }
            setHeader("Location", newValue)
        }

        var cookies: [String] = []
        for header in headers where header.name.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
            cookies.append(stripCookieDomain(header.value))
        }
        if !cookies.isEmpty {
            removeHeaders(["Set-Cookie"])
            for cookie in cookies {
                headers.append(HTTPHeaderField(name: "Set-Cookie", value: cookie))
            }
        }

        setHeader("Connection", "close")
    }

    private func stripCookieDomain(_ cookie: String) -> String {
        let parts = cookie.components(separatedBy: ";")
        let kept = parts.dropFirst().filter { part in
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            return !trimmed.lowercased().hasPrefix("domain=")
        }
        guard let first = parts.first else { return cookie }
        return ([first] + kept).joined(separator: ";")
    }

    func serializedStartLine() -> String {
        switch kind {
        case .request(let method, let target, let version):
            return "\(method) \(target) \(version)"
        case .response(let version, let status, let reason):
            return [version, status, reason].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }
}
