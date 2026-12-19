import Foundation

struct ServerAddress: Equatable {
    let host: String
    let url: URL

    init?(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 128 else { return nil }
        let suppliedURL = text.contains("://") ? text : "https://" + text
        guard let parts = URLComponents(string: suppliedURL),
              parts.scheme == "https", let host = parts.host,
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              parts.port == nil || parts.port == 8766,
              suppliedURL.range(of: "^https://[0-9.]+(?::8766)?/?$", options: .regularExpression) != nil,
              Self.isPrivateIPv4(host),
              let origin = URL(string: "https://\(host):8766/") else { return nil }
        self.host = host
        self.url = origin
    }

    static func isPrivateIPv4(_ value: String) -> Bool {
        let components = value.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 4 else { return false }
        let numbers = components.compactMap { component -> Int? in
            guard let value = Int(component), (0...255).contains(value), String(value) == component else { return nil }
            return value
        }
        guard numbers.count == 4 else { return false }
        return numbers[0] == 10 ||
            (numbers[0] == 172 && (16...31).contains(numbers[1])) ||
            (numbers[0] == 192 && numbers[1] == 168)
    }

    func contains(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == host && url.port == 8766 && url.user == nil && url.password == nil
    }

    func permitsDownload(_ url: URL) -> Bool {
        if contains(url) { return true }
        guard url.scheme == "blob", let embedded = URL(string: String(url.absoluteString.dropFirst("blob:".count))) else {
            return false
        }
        return contains(embedded)
    }
}

enum DownloadRules {
    static let maximumBytes = 32 * 1024 * 1024
    static let maximumBase64Length = ((maximumBytes + 2) / 3) * 4

    static func safeFileName(_ suggested: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " ._-()（）"))
        let cleaned = String(suggested.precomposedStringWithCanonicalMapping.unicodeScalars.map {
            allowed.contains($0) ? Character(String($0)) : "_"
        }.prefix(120)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { return "工作台文件" }
        // Keep a conservative UTF-8 filename bound for APFS and the system share sheet.
        return String(cleaned.prefix(60))
    }

    static func decode(_ value: String) -> Data? {
        guard value.utf8.count <= maximumBase64Length,
              let data = Data(base64Encoded: value), data.count <= maximumBytes else { return nil }
        return data
    }
}
