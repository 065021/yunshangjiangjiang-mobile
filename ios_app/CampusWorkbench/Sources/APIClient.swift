import Foundation
import Security

struct APIError: LocalizedError {
    let message: String
    let status: Int?
    var pause: JSON? = nil

    var errorDescription: String? { message }
    var isApproval: Bool { pause != nil }
}

private struct APIResponse {
    let data: Data
    let response: HTTPURLResponse
}

/// Stores the paired device token in the iOS Keychain. The token is scoped to the exact
/// `https://host:8766/` origin, so pairing never follows a newly entered server address.
enum KeychainStore {
    private static let service = "com.yunshangjiangjiang.workbench.session"

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    static func read(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        let query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func remove(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }
}

/// Thin native client for the existing `/api/{op}` JSON API. No web view is involved:
/// every request is a plain HTTPS POST carrying the `X-Campus: 1` header and the keychain token.
struct APIClient {
    let address: ServerAddress
    let token: String?
    private let session: URLSession

    init(address: ServerAddress, token: String?) {
        self.address = address
        self.token = token
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 600
        self.session = URLSession(configuration: configuration)
    }

    private func makeRequest(_ op: String, _ body: JSON, timeout: TimeInterval) throws -> URLRequest {
        guard let url = URL(string: "api/\(op)", relativeTo: address.url)?.absoluteURL else {
            throw APIError(message: "电脑工作台地址无效。", status: nil)
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("1", forHTTPHeaderField: "X-Campus")
        if let token, !token.isEmpty {
            request.setValue("campus=\(token)", forHTTPHeaderField: "Cookie")
        }
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        } catch {
            throw APIError(message: "请求内容无法编码。", status: nil)
        }
        return request
    }

    private func send(_ op: String, _ body: JSON, timeout: TimeInterval) async throws -> APIResponse {
        let request = try makeRequest(op, body, timeout: timeout)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError(message: "服务器响应无效。", status: nil)
            }
            if !(200..<300).contains(http.statusCode) {
                throw Self.serverError(from: data, status: http.statusCode)
            }
            return APIResponse(data: data, response: http)
        } catch let error as APIError {
            throw error
        } catch let error as URLError {
            throw APIError(message: Self.message(for: error), status: nil)
        } catch {
            throw APIError(message: "请求失败：\(error.localizedDescription)", status: nil)
        }
    }

    /// Calls an operation and decodes its JSON response.
    func call(_ op: String, _ body: JSON = [:], timeout: TimeInterval = 45) async throws -> Any {
        let result = try await send(op, body, timeout: timeout)
        guard !result.data.isEmpty else { return [:] as JSON }
        do {
            return try JSONSerialization.jsonObject(with: result.data, options: [.fragmentsAllowed])
        } catch {
            throw APIError(message: "服务器返回了无法解析的数据。", status: result.response.statusCode)
        }
    }

    /// Calls an operation whose success response is binary (resume PDF/DOCX export).
    func raw(_ op: String, _ body: JSON = [:], timeout: TimeInterval = 60) async throws -> Data {
        try await send(op, body, timeout: timeout).data
    }

    /// Redeems a one-time pairing code and returns the newly issued device token.
    func pair(code: String, name: String) async throws -> String {
        let result = try await send("pair", ["code": code, "name": name], timeout: 30)
        guard let value = Self.sessionToken(from: result.response), !value.isEmpty else {
            throw APIError(message: "服务器未返回有效的配对凭据，请重试。", status: nil)
        }
        return value
    }

    /// Extracts the `campus` cookie value from a pairing response.
    static func sessionToken(from response: HTTPURLResponse) -> String? {
        let header = response.value(forHTTPHeaderField: "Set-Cookie") ?? ""
        for part in header.split(separator: ";") {
            let piece = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if piece.hasPrefix("campus=") {
                let value = String(piece.dropFirst("campus=".count))
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    private static func serverError(from data: Data, status: Int) -> APIError {
        var detail = ""
        if let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? JSON {
            detail = (object["error"] as? String) ?? (object["detail"] as? String) ?? ""
        }
        if status == 401 {
            return APIError(message: "配对已失效，请在电脑工作台重新生成配对码并重新配对。", status: 401)
        }
        if detail.isEmpty { detail = "服务器返回错误（HTTP \(status)）。" }
        return APIError(message: detail, status: status)
    }

    private static func message(for error: URLError) -> String {
        switch error.code {
        case .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
             .secureConnectionFailed, .clientCertificateRejected, .clientCertificateRequired:
            return "HTTPS 证书验证失败。请先在 iPad 上安装并完全信任电脑工作台的 CA 证书，然后重连。"
        case .timedOut:
            return "连接超时。请确认电脑工作台正在运行、设备处于同一局域网，并允许本机网络访问。"
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
             .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return "暂时无法连接。请确认电脑服务正在运行、设备处于同一局域网并已允许本机网络访问。"
        case .cancelled:
            return "请求已取消。"
        default:
            return "暂时无法连接。请稍后重试。\n\(error.localizedDescription)"
        }
    }
}
