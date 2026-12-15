import Foundation

enum OALoginError: LocalizedError {
    case network(String)
    case badResponse(String)
    case server(String)
    case captchaRequired

    var errorDescription: String? {
        switch self {
        case .network(let m): return m
        case .badResponse(let m): return "服务器返回异常：\(m)"
        case .server(let m): return m
        case .captchaRequired: return "请输入验证码"
        }
    }
}

struct OALoginSettings: Decodable {
    let loginValide: [String]?
    var needsCaptcha: Bool {
        (loginValide ?? []).contains("lv01")
    }
}

private struct OALoginSettingResponse: Decodable {
    let status: String
    let data: OALoginSettings?
}

private struct OALoginResponse: Decodable {
    struct Payload: Decodable {
        let bsessionid: String?
    }
    let status: String
    let msg: String?
    let data: Payload?
}

/// 与 OA 后端交互：验证码、登录
final class OALoginClient {
    /// OA 登录页内置的 RSA 公钥（来自 /bsys/portal/system/js/login.js）
    static let publicKeyBase64 = "MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQCdM2q4k+aC7vHJhgFQnAoMS4RDocGcSdMzVQ+vcl/GccCBKM4vP8k0RHbimgStrPm7P60mYmVEt8MQpXUdvIlvzLWlNkHyS0qekuNnXTzsSVlaVaCG7JenER5u2IFx/hsaQYEKCaznzght8akyB1S8eKcNn6kBlZNFPdqNwtTmRwIDAQAB"

    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 40
        configuration.httpCookieStorage = .shared
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = [
            "Accept-Language": "zh-CN,zh;q=0.9",
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 WenshanOA",
        ]
        self.session = URLSession(configuration: configuration)
    }

    func fetchSettings() async throws -> OALoginSettings {
        var request = URLRequest(url: baseURL.appendingPathComponent("/bsys/system/public/login/setting"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (data, _) = try await send(request)
        let response = try decode(OALoginSettingResponse.self, from: data)
        return response.data ?? OALoginSettings(loginValide: ["lv01"])
    }

    func fetchCaptchaImage() async throws -> Data {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("/bsys/system/public/login/certpic"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "fd", value: String(Int(Date().timeIntervalSince1970 * 1000)))]
        guard let url = components?.url else {
            throw OALoginError.badResponse("验证码地址生成失败")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let (data, _) = try await send(request)
        guard !data.isEmpty else {
            throw OALoginError.badResponse("验证码为空")
        }
        return data
    }

    func login(username: String, password: String, captcha: String, unitCode: String) async throws -> String {
        let encrypted: String
        do {
            encrypted = try RSAEncryptor.encrypt(password, publicKeyBase64: Self.publicKeyBase64)
        } catch {
            throw OALoginError.server((error as? LocalizedError)?.errorDescription ?? "密码加密失败")
        }

        // 与网页端一致：先对 Base64 做一次 encodeURIComponent，再作为表单值提交
        let percentEncodedPassword = encrypted
            .replacingOccurrences(of: "+", with: "%2B")
            .replacingOccurrences(of: "/", with: "%2F")
            .replacingOccurrences(of: "=", with: "%3D")

        let body = [
            "username=" + Self.formEncode(username),
            "password=" + Self.formEncode(percentEncodedPassword),
            "certImgCode=" + Self.formEncode(captcha),
            "unitCode=" + Self.formEncode(unitCode),
        ].joined(separator: "&")

        var request = URLRequest(url: baseURL.appendingPathComponent("/bsys/loginAsAction"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("pc", forHTTPHeaderField: "_ck")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(
            baseURL.absoluteString + "/bsys/portal/login-jyj.html",
            forHTTPHeaderField: "Referer"
        )
        request.httpBody = Data(body.utf8)

        let (data, _) = try await send(request)
        let response = try decode(OALoginResponse.self, from: data)

        guard response.status == "SUCCESS" else {
            throw OALoginError.server(response.msg?.isEmpty == false ? response.msg! : "登录失败")
        }
        guard let sessionID = response.data?.bsessionid, !sessionID.isEmpty else {
            throw OALoginError.badResponse("未取得会话标识")
        }
        return sessionID
    }

    /// 从部署的登录页里自动识别机构码（unitCode）。
    /// 不同单位部署的登录页地址不同，这里走 `/bsys/` 让服务端 302 到本部署的登录页。
    func fetchUnitCode() async throws -> String? {
        let candidates = ["/bsys/", "/bsys/portal/login-jyj.html", "/bsys/portal/login.html"]
        for path in candidates {
            var request = URLRequest(url: baseURL.appendingPathComponent(path))
            request.timeoutInterval = 20
            request.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 WenshanOA",
                forHTTPHeaderField: "User-Agent"
            )
            guard let (data, _) = try? await session.data(for: request),
                  let html = String(data: data, encoding: .utf8) else {
                OALog.log("fetchUnitCode \(path) 请求失败")
                continue
            }
            if let code = Self.parseUnitCode(from: html) {
                OALog.log("fetchUnitCode \(path) -> \(code) (bytes=\(data.count))")
                return code
            }
            OALog.log("fetchUnitCode \(path) 未解析到机构码 (bytes=\(data.count))")
        }
        OALog.log("fetchUnitCode 全部候选路径均失败")
        return nil
    }

    static func parseUnitCode(from html: String) -> String? {
        let patterns = [
            "id=[\"']unitCode[\"'][^>]*>\\s*([A-Za-z0-9_-]{2,64})\\s*<",
            "unitCode[\"']?\\s*[:=]\\s*[\"']([A-Za-z0-9_-]{2,64})[\"']",
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: html) {
                let value = String(html[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    /// 登录后访问 /switch 页，让服务端把 _as_bsessionid 写入 Cookie（原生接口复用该会话）
    func establishSession(bsessionID: String) async throws {
        var request = URLRequest(url: switchURL(sessionID: bsessionID))
        request.timeoutInterval = 20
        request.setValue(
            baseURL.absoluteString + "/bsys/portal/login-jyj.html",
            forHTTPHeaderField: "Referer"
        )
        _ = try? await session.data(for: request)
    }

    /// 返回登录后的跳转地址（会写入 _as_bsessionid Cookie）
    func switchURL(sessionID: String) -> URL {
        baseURL.appendingPathComponent("/bsys/portal/\(sessionID)/switch")
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw OALoginError.badResponse("非 HTTP 响应")
            }
            return (data, http)
        } catch let error as OALoginError {
            throw error
        } catch {
            throw OALoginError.network(
                "网络不可达（\(error.localizedDescription)）。请检查代理配置或当前网络。"
            )
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            let preview = String(data: data.prefix(120), encoding: .utf8) ?? ""
            throw OALoginError.badResponse(preview.isEmpty ? "无法解析响应" : preview)
        }
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
