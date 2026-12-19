import SwiftUI
import UIKit

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
    let directory: URL
}

/// App-wide connection state and the single path through which native views call the workbench API.
/// The model owns the keychain token, the status probe, automatic re-pairing and AI cost approval.
@MainActor
final class SessionModel: ObservableObject {
    enum Phase: Equatable {
        case idle, connecting, unpaired, ready, failed(String)
    }

    struct ApprovalPrompt {
        let detail: String
        let continuation: CheckedContinuation<Bool, Never>
    }

    @Published private(set) var address: ServerAddress?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var statusSnapshot: JSON = [:]
    @Published var error: String?
    @Published var approvalPrompt: ApprovalPrompt?
    @Published var sharedFile: SharedFile?

    private(set) var api: APIClient?
    private let addressKey = "campus.server.origin"
    private var bootstrapped = false

    init() {
        if let saved = UserDefaults.standard.string(forKey: addressKey), let parsed = ServerAddress(saved) {
            self.address = parsed
        }
    }

    func bootstrap() async {
        guard !bootstrapped else { return }
        bootstrapped = true
        guard address != nil else { return }
        if api == nil, let address { makeClient(for: address) }
        await probe()
    }

    private func makeClient(for newAddress: ServerAddress) {
        let stored = KeychainStore.read(account: newAddress.url.absoluteString)
        api = APIClient(address: newAddress, token: stored)
    }

    /// Accepts a workbench address, persists it and immediately probes it. A different origin
    /// never receives the previous server's device token.
    @discardableResult
    func connect(_ raw: String) async -> Bool {
        guard let newAddress = ServerAddress(raw) else {
            error = "请输入电脑的局域网 IPv4 地址，例如 https://192.168.1.100:8766/。"
            return false
        }
        if address != newAddress {
            if let old = address {
                KeychainStore.remove(account: old.url.absoluteString)
            }
            address = newAddress
            UserDefaults.standard.set(newAddress.url.absoluteString, forKey: addressKey)
            statusSnapshot = [:]
            makeClient(for: newAddress)
        } else if api == nil {
            makeClient(for: newAddress)
        }
        await probe()
        return true
    }

    func probe() async {
        guard let address else { return }
        if api == nil { makeClient(for: address) }
        guard let api else { return }
        phase = .connecting
        do {
            let value = try await api.call("status", timeout: 20)
            statusSnapshot = asJSON(value)
            phase = .ready
        } catch let err as APIError {
            if err.status == 401 {
                // Keep the client; pair works even when the stored device session was revoked.
                KeychainStore.remove(account: address.url.absoluteString)
                statusSnapshot = [:]
                phase = .unpaired
            } else {
                phase = .failed(err.message)
            }
        } catch {
            phase = .failed(errorMessage(error))
        }
    }

    func retry() {
        Task { await probe() }
    }

    /// Redeems a one-time code. On success the issued token replaces the old keychain entry.
    @discardableResult
    func pair(code: String, name: String) async -> Bool {
        guard let address, let current = api else {
            error = "请先填写电脑工作台地址并重试。"
            return false
        }
        let normalized = trimmed(code).lowercased()
        guard normalized.count == 8 else {
            error = "请输入电脑生成的 8 位配对码。"
            return false
        }
        let deviceName = trimmed(name).isEmpty ? "我的 iPad" : String(trimmed(name).prefix(80))
        phase = .connecting
        do {
            let token = try await current.pair(code: normalized, name: deviceName)
            KeychainStore.write(token, account: address.url.absoluteString)
            api = APIClient(address: address, token: token)
            await probe()
            return phase == .ready
        } catch let err as APIError {
            if let status = err.status, [400, 401, 403, 429].contains(status) {
                phase = .unpaired
            } else {
                phase = .failed(err.message)
            }
            error = err.message
            return false
        } catch {
            let message = errorMessage(error)
            phase = .failed(message)
            self.error = message
            return false
        }
    }

    /// Revokes this device on the server (best effort), removes the local keychain token and
    /// deletes the remembered address so the app returns to the native connection screen.
    func forget() async {
        if let api, phase == .ready {
            _ = try? await api.call("device_logout", timeout: 15)
        }
        if let address {
            KeychainStore.remove(account: address.url.absoluteString)
        }
        if let prompt = approvalPrompt {
            approvalPrompt = nil
            prompt.continuation.resume(returning: false)
        }
        UserDefaults.standard.removeObject(forKey: addressKey)
        api = nil
        address = nil
        phase = .idle
        statusSnapshot = [:]
    }

    // MARK: - Operation calls with approval handling

    /// Calls an API operation. If the server asks for cost confirmation, the user is prompted and
    /// the same operation is retried once with the one-time approval token.
    func call(_ op: String, _ body: JSON = [:], timeout: TimeInterval = 45) async throws -> Any {
        let result = try await callDirect(op, body, timeout: timeout)
        if let object = result as? JSON, let pause = object["pause"] as? JSON {
            let approved = await requestApproval(pause)
            guard approved else {
                throw APIError(message: "已取消：本次操作需确认费用后才会继续。", status: nil)
            }
            guard let token = pause["approval"] as? String, !token.isEmpty else {
                throw APIError(message: "服务器未提供审批凭据，请重试。", status: nil)
            }
            var next = body
            next["allow"] = true
            next["approval"] = token
            return try await callDirect(op, next, timeout: timeout)
        }
        return result
    }

    private func callDirect(_ op: String, _ body: JSON, timeout: TimeInterval) async throws -> Any {
        guard let api else {
            throw APIError(message: "尚未连接电脑工作台。", status: nil)
        }
        do {
            let value = try await api.call(op, body, timeout: timeout)
            if op == "status" { statusSnapshot = asJSON(value) }
            return value
        } catch let err as APIError {
            if err.status == 401, phase == .ready { handleUnauthorized() }
            throw err
        }
    }

    /// Fetches a binary API response (resume export). Errors still arrive as JSON APIError.
    func rawCall(_ op: String, _ body: JSON = [:], timeout: TimeInterval = 60) async throws -> Data {
        guard let api else {
            throw APIError(message: "尚未连接电脑工作台。", status: nil)
        }
        do {
            return try await api.raw(op, body, timeout: timeout)
        } catch let err as APIError {
            if err.status == 401, phase == .ready { handleUnauthorized() }
            throw err
        }
    }

    private func handleUnauthorized() {
        if let address { KeychainStore.remove(account: address.url.absoluteString) }
        statusSnapshot = [:]
        phase = .unpaired
    }

    private func requestApproval(_ pause: JSON) async -> Bool {
        if approvalPrompt != nil { return false }
        let detail = approvalDetail(pause)
        return await withCheckedContinuation { continuation in
            approvalPrompt = ApprovalPrompt(detail: detail, continuation: continuation)
        }
    }

    func resolveApproval(_ approved: Bool) {
        guard let prompt = approvalPrompt else { return }
        approvalPrompt = nil
        prompt.continuation.resume(returning: approved)
    }

    private func approvalDetail(_ pause: JSON) -> String {
        var lines: [String] = ["本次 AI 操作可能产生费用，是否继续？"]
        if let estimate = asNumber(pause["estimate"]) {
            lines.append("预计费用：¥" + numberText(estimate, digits: 4))
        } else {
            lines.append("预计费用：未知（尚未配置完整的输入/输出单价）。")
        }
        if let remaining = asNumber(pause["remaining"]) {
            lines.append("当前预算剩余：¥" + numberText(remaining, digits: 4))
        }
        let unknown = asInt(pause["unknown"])
        if unknown > 0 { lines.append("近期有 \(unknown) 次调用费用未知，可能已超出预算。") }
        lines.append("确认后本次调用才会发出。")
        return lines.joined(separator: "\n")
    }

    // MARK: - Sharing exported files

    static func newDownloadDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CampusExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        return directory
    }

    /// Writes exported bytes into a temporary directory and opens the system share sheet.
    func share(data: Data, filename: String) {
        do {
            let directory = try SessionModel.newDownloadDirectory()
            let url = directory.appendingPathComponent(DownloadRules.safeFileName(filename), isDirectory: false)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            sharedFile = SharedFile(url: url, directory: directory)
        } catch {
            self.error = "无法准备导出文件，请重试。"
        }
    }
}
