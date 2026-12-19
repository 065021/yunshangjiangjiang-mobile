import SwiftUI
import WebKit

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
    let directory: URL
}

struct ExternalLink: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class SessionModel: ObservableObject {
    enum Phase: Equatable {
        case idle, connecting, ready, failed(String)
    }

    @Published private(set) var address: ServerAddress?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var clearing = false
    @Published private(set) var generation = UUID()
    @Published var externalLink: ExternalLink?
    @Published var sharedFile: SharedFile?
    @Published var error: String?

    weak var webView: WKWebView?
    private let addressKey = "campus.server.origin"

    init() {
        if let saved = UserDefaults.standard.string(forKey: addressKey), let address = ServerAddress(saved) {
            self.address = address
            phase = .connecting
        }
    }

    func connect(_ raw: String) -> Bool {
        guard !clearing else { return false }
        guard let newAddress = ServerAddress(raw) else {
            error = "请输入电脑的局域网 IPv4 地址，例如 https://192.168.1.100:8766/。"
            return false
        }
        if address == newAddress {
            retry()
            return true
        }
        // A different server must obtain a new pairing session; credentials do not follow the new origin.
        address = nil
        webView?.stopLoading()
        webView = nil
        clearWebsiteData { [weak self] in self?.activate(newAddress) }
        return true
    }

    private func activate(_ newAddress: ServerAddress) {
        address = newAddress
        UserDefaults.standard.set(newAddress.url.absoluteString, forKey: addressKey)
        generation = UUID()
        phase = .connecting
    }

    func retry() {
        guard let address else { return }
        phase = .connecting
        if let webView {
            webView.load(URLRequest(url: address.url, timeoutInterval: 20))
        } else {
            generation = UUID()
        }
    }

    func forget() {
        guard !clearing else { return }
        webView?.stopLoading()
        webView = nil
        address = nil
        phase = .idle
        UserDefaults.standard.removeObject(forKey: addressKey)
        clearWebsiteData {}
    }

    private func clearWebsiteData(completion: @escaping @MainActor () -> Void) {
        clearing = true
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                self?.clearing = false
                completion()
            }
        }
    }

    func status(_ next: Phase, from browser: WKWebView) {
        guard browser === webView else { return }
        phase = next
    }

    func requestExternal(_ url: URL) {
        guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
            error = "暂不打开该链接。请使用可信 HTTPS 来源。"
            return
        }
        externalLink = ExternalLink(url: url)
    }

    static func newDownloadDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CampusDownload-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        return directory
    }

    func share(_ file: SharedFile) {
        guard sharedFile == nil else {
            try? FileManager.default.removeItem(at: file.directory)
            error = "请先处理当前待保存文件。"
            return
        }
        sharedFile = file
    }
}
