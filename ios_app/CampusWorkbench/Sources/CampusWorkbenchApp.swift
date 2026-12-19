import SwiftUI
import UIKit

@main
@MainActor
struct CampusWorkbenchApp: App {
    @StateObject private var session = SessionModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: session)
        }
    }
}

@MainActor
struct RootView: View {
    @ObservedObject var model: SessionModel
    @State private var settings = false
    @Environment(\.openURL) private var openURL
    private let accent = Color(red: 0.07, green: 0.42, blue: 0.37)

    var body: some View {
        NavigationStack {
            Group {
                if let address = model.address {
                    ZStack {
                        BrowserView(address: address, model: model)
                            .id(model.generation)
                        if case let .failed(reason) = model.phase {
                            VStack(spacing: 16) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 44, weight: .medium))
                                    .foregroundStyle(accent)
                                Text("连接中断").font(.title2.bold())
                                Text(reason)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("重新连接") { model.retry() }
                                    .buttonStyle(.borderedProminent).tint(accent)
                                Button("更换电脑地址") { settings = true }
                                    .buttonStyle(.bordered)
                            }
                            .padding(28)
                            .frame(maxWidth: 420)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
                            .padding(24)
                        } else if model.phase == .connecting {
                            VStack {
                                ProgressView("正在连接电脑…")
                                    .padding(18)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                                Spacer()
                            }
                            .padding(.top, 16)
                            .allowsHitTesting(false)
                        }
                    }
                    .navigationTitle("云上江江")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Label(model.phase == .ready ? "已连接" : "连接中", systemImage: "circle.fill")
                                .font(.caption)
                                .foregroundStyle(model.phase == .ready ? accent : .secondary)
                                .accessibilityLabel(model.phase == .ready ? "工作台已连接" : "工作台连接未就绪")
                        }
                        ToolbarItemGroup(placement: .navigationBarTrailing) {
                            Button { model.retry() } label: { Image(systemName: "arrow.clockwise") }
                                .accessibilityLabel("重新连接工作台")
                            Button { settings = true } label: { Image(systemName: "desktopcomputer") }
                                .accessibilityLabel("电脑连接设置")
                        }
                    }
                } else {
                    ConnectionView(model: model, dismissOnConnect: false)
                        .navigationTitle("连接个人工作台")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .tint(accent)
        .sheet(isPresented: $settings) {
            NavigationStack {
                ConnectionView(model: model, dismissOnConnect: true)
                    .navigationTitle("电脑连接")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { settings = false }
                        }
                    }
            }
        }
        .sheet(item: $model.sharedFile) { item in
            ActivitySheet(item: item)
        }
        .alert(item: $model.externalLink) { item in
            Alert(title: Text("在系统浏览器打开"),
                  message: Text(item.url.host ?? ""),
                  primaryButton: .default(Text("打开")) { openURL(item.url) },
                  secondaryButton: .cancel(Text("取消")))
        }
        .alert("工作台提示", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("知道了", role: .cancel) { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }
}

@MainActor
private struct ConnectionView: View {
    @ObservedObject var model: SessionModel
    let dismissOnConnect: Bool
    @State private var input = ""
    @State private var inputError: String?
    @State private var confirmForget = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "desktopcomputer.and.ipad")
                        .font(.system(size: 42, weight: .medium))
                        .foregroundStyle(.tint)
                    Text("云上江江").font(.largeTitle.bold())
                    Text("同一份个人资料，电脑、手机和平板共享。")
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))

                VStack(alignment: .leading, spacing: 14) {
                    Text("电脑工作台地址").font(.headline)
                    TextField("https://192.168.1.100:8766/", text: $input)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(connect)
                        .padding(13)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    if let inputError {
                        Text(inputError).font(.caption).foregroundStyle(.red)
                    }
                    Button(action: connect) {
                        Label(model.clearing ? "准备连接…" : "连接工作台", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.clearing)
                }
                .padding(20)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))

                VStack(alignment: .leading, spacing: 12) {
                    Label("安全配对", systemImage: "lock.shield").font(.headline)
                    Label("在电脑工作台的系统设置中查看 HTTPS 局域网地址，确认 iPad 和电脑处于同一网络。", systemImage: "network")
                    Label("从电脑下载自己的 campus-ca.crt，通过可信方式传到 iPad。在设置中安装描述文件，并在「通用 → 关于本机 → 证书信任设置」开启完全信任。", systemImage: "checkmark.shield")
                    Label("连接成功后在工作台页面输入电脑生成的一次性配对码。", systemImage: "number")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(20)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))

                if model.address != nil {
                    Button("断开并忘记此电脑", role: .destructive) { confirmForget = true }
                        .buttonStyle(.bordered)
                        .disabled(model.clearing)
                }
            }
            .frame(maxWidth: 560)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .onAppear { input = model.address?.url.absoluteString ?? "" }
        .confirmationDialog("清除本应用的电脑连接和配对会话？", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("断开并忘记", role: .destructive) {
                model.forget()
                if dismissOnConnect { dismiss() }
            }
        }
    }

    private func connect() {
        guard ServerAddress(input) != nil else {
            inputError = "请输入可信局域网 IPv4 地址和 HTTPS 8766 端口。"
            return
        }
        inputError = nil
        if model.connect(input), dismissOnConnect { dismiss() }
    }
}

@MainActor
private struct ActivitySheet: UIViewControllerRepresentable {
    let item: SharedFile

    final class Coordinator {
        let directory: URL
        init(directory: URL) { self.directory = directory }
        func cleanup() { try? FileManager.default.removeItem(at: directory) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(directory: item.directory) }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [item.url], applicationActivities: nil)
        let directory = item.directory
        controller.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: directory)
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIActivityViewController, coordinator: Coordinator) {
        coordinator.cleanup()
    }
}
