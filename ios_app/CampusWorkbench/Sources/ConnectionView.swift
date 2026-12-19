import SwiftUI
import UIKit

/// Native onboarding and pairing screen. No web view is involved: the address is probed with
/// JSON, the device token is stored in the keychain, and the pairing code is redeemed directly.
struct ConnectionView: View {
    @EnvironmentObject private var model: SessionModel
    @State private var serverText = ""
    @State private var code = ""
    @State private var deviceName = UIDevice.current.name
    @State private var showForget = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case server, code, name }

    private var busy: Bool { model.phase == .connecting }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    brandHeader
                    connectionCard
                    helpCard
                    footer
                }
                .frame(maxWidth: 780)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, proxy.size.width > 820 ? 40 : 20)
                .padding(.top, 36)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(background.ignoresSafeArea())
        }
        .onAppear {
            if serverText.isEmpty {
                serverText = model.address?.url.absoluteString ?? ""
            }
        }
        .onChange(of: model.phase) { phase in
            if phase == .unpaired { focus = .code }
        }
        .confirmationDialog("忘记这台设备？", isPresented: $showForget, titleVisibility: .visible) {
            Button("忘记并清除本机凭据", role: .destructive) {
                Task {
                    await model.forget()
                    serverText = ""
                    code = ""
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将撤销本机的设备会话并删除钥匙串中的配对凭据；电脑上的文件和数据不受影响。")
        }
    }

    // MARK: - Header and decoration

    private var brandHeader: some View {
        HStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 25, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.accent, Color(red: 0.10, green: 0.28, blue: 0.27)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 86, height: 86)
                    .shadow(color: Palette.accent.opacity(0.28), radius: 16, y: 8)
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("云上江江")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                Text("江苏大学 · 个人校园工作台")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    private var background: some View {
        ZStack {
            Palette.background
            Circle()
                .fill(Palette.accent.opacity(0.12))
                .frame(width: 460, height: 460)
                .blur(radius: 70)
                .offset(x: -300, y: -310)
            Circle()
                .fill(Palette.warm.opacity(0.14))
                .frame(width: 400, height: 400)
                .blur(radius: 80)
                .offset(x: 330, y: 330)
        }
    }

    // MARK: - Connection card

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeading(title: "连接到电脑工作台",
                           subtitle: "输入电脑首页显示的 HTTPS 地址，使用同一 Wi-Fi 保持连接。",
                           icon: "link")
            HStack(spacing: 12) {
                Image(systemName: "globe")
                    .foregroundStyle(Palette.accent)
                TextField("https://192.168.x.x:8766/", text: $serverText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                    .focused($focus, equals: .server)
                    .submitLabel(.go)
                    .onSubmit(connectTapped)
                if !serverText.isEmpty {
                    Button {
                        serverText = ""
                        focus = .server
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空地址")
                }
            }
            .padding(14)
            .background(Palette.field)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 12) {
                Button(action: connectTapped) {
                    HStack(spacing: 8) {
                        if busy && model.phase == .connecting && model.address == nil {
                            ProgressView().tint(.white)
                        }
                        Image(systemName: "antenna.radiowaves.left.and.right")
                        Text("连接工作台")
                    }
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(trimmed(serverText).isEmpty || busy)

                if model.address != nil {
                    Button("忘记此设备") { showForget = true }
                        .buttonStyle(SecondaryActionButtonStyle())
                }
            }

            Divider()
            statusArea
        }
        .card(padding: 26)
    }

    @ViewBuilder
    private var statusArea: some View {
        switch model.phase {
        case .idle:
            statusLine(icon: "wifi", color: .secondary,
                       text: "尚未连接。请先启动电脑端工作台，并确保两台设备在同一局域网。")
        case .connecting:
            HStack(spacing: 12) {
                ProgressView()
                Text(model.address == nil ? "正在验证地址…" : "正在连接电脑工作台…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        case .ready:
            statusLine(icon: "checkmark.circle.fill", color: Palette.accent, text: "已连接，正在打开工作台…")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 12) {
                statusLine(icon: "exclamationmark.triangle.fill", color: Palette.warm, text: "暂时无法连接")
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await model.probe() }
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryActionButtonStyle())
            }
        case .unpaired:
            pairingSection
        }
    }

    private func statusLine(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusLine(icon: "lock.shield.fill", color: Palette.warm,
                       text: "这台 iPad 尚未配对。在电脑工作台点击「连接 iPad」生成 8 位配对码，然后在此输入：")

            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .foregroundStyle(Palette.accent)
                TextField("8 位配对码", text: $code)
                    .font(.system(.title3, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .code)
                    .submitLabel(.done)
                    .onSubmit(pairTapped)
            }
            .padding(14)
            .background(Palette.field)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 12) {
                Image(systemName: "ipad")
                    .foregroundStyle(Palette.accent)
                TextField("设备名称（例如：我的 iPad）", text: $deviceName)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .name)
            }
            .padding(14)
            .background(Palette.field)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Button(action: pairTapped) {
                Label("配对并进入", systemImage: "arrow.right.circle.fill")
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .disabled(trimmed(code).isEmpty || busy)

            Text("配对码仅可使用一次。配对成功后，本机钥匙串会保存独立的设备凭据，你可以随时在电脑工作台撤销。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.accentSoft.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Help

    private var helpCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeading(title: "第一次连接？", subtitle: "三步准备你的原生 iPad 工作台", icon: "sparkles")
            helpRow(number: "1", icon: "desktopcomputer",
                    title: "保持电脑工作台运行",
                    detail: "在电脑上打开工作台首页，并确认 iPad 与电脑连接同一个 Wi-Fi。")
            helpRow(number: "2", icon: "checkmark.shield",
                    title: "信任本地 HTTPS 证书",
                    detail: "若这是首次使用，请按电脑提示在 iPad 安装并完全信任「云上江江」本地 CA。地址栏必须是 https://。")
            helpRow(number: "3", icon: "ipad.and.iphone",
                    title: "配对这台设备",
                    detail: "在电脑上生成配对码后，在上方输入即可。之后所有页面都在本应用内原生打开，不再加载网页。")
        }
        .card(padding: 26)
    }

    private func helpRow(number: String, icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle()
                    .fill(Palette.accentSoft)
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.accent)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Text(number)
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(Palette.accent.opacity(0.55))
                .padding(.top, 2)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
            Text("本地优先 · 数据保存在你的电脑 · 原生界面不加载网页")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    // MARK: - Actions

    private func connectTapped() {
        guard !busy else { return }
        focus = nil
        Task { await model.connect(serverText) }
    }

    private func pairTapped() {
        guard !busy else { return }
        focus = nil
        Task { await model.pair(code: code, name: deviceName) }
    }
}

struct PrimaryActionButtonStyle: ButtonStyle {
    var fill: Color = Palette.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded))
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(minHeight: 46)
            .foregroundStyle(.white)
            .background(fill.opacity(configuration.isPressed ? 0.82 : 1),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    var tint: Color = Palette.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline.weight(.semibold), design: .rounded))
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .foregroundStyle(tint)
            .background(tint.opacity(configuration.isPressed ? 0.16 : 0.09),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
