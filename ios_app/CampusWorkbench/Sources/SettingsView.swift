import SwiftUI

/// Connection details, AI usage and build information for the native iPad client.
/// API keys, model pricing and trust settings intentionally remain on the computer.
struct SettingsView: View {
    @EnvironmentObject private var model: SessionModel

    @State private var data: JSON?
    @State private var loading = true
    @State private var refreshing = false
    @State private var errorText = ""
    @State private var showForgetDialog = false

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !errorText.isEmpty {
                    ErrorBanner(message: errorText) {
                        Task { await load() }
                    }
                }

                connectionSection

                if let data {
                    usageSection(asJSON(data["usage"]))
                    modelSection(asJSON(data["cfg"]))
                } else if loading {
                    LoadingStateView(text: "正在读取工作台设置…")
                        .card()
                } else {
                    EmptyStateView(
                        icon: "wifi.slash",
                        title: "暂时无法读取用量",
                        message: "请确认电脑工作台在线后重试。"
                    )
                    .card()
                }

                aboutSection
            }
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 32)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("连接与设置")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await load() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(refreshing)
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("断开与这台电脑的连接？", isPresented: $showForgetDialog, titleVisibility: .visible) {
            Button("断开并忘记", role: .destructive) {
                Task { await model.forget() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会撤销这台 iPad 的设备令牌并删除本机保存的地址和密钥缓存。之后需要电脑端新生成的 8 位配对码才能重新连接。")
        }
    }

    // MARK: - Connection

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "电脑工作台",
                subtitle: "通过局域网 HTTPS 直连，不经过云端中转",
                icon: "lock.shield.fill"
            )
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Palette.accent.opacity(0.12))
                            .frame(width: 46, height: 46)
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Palette.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.address?.url.host ?? "电脑工作台")
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Palette.accent)
                                .frame(width: 7, height: 7)
                            Text("已配对 · 工作台在线")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    Pill(text: "TLS 加密")
                }
                Divider()
                InfoRow(label: "服务器", value: model.address?.url.absoluteString ?? "—")
                InfoRow(label: "连接方式", value: "局域网 HTTPS · 设备令牌保存在钥匙串")
                InfoRow(label: "客户端", value: "原生 SwiftUI · 不经过网页视图")
            }
            .card()

            VStack(alignment: .leading, spacing: 6) {
                Label("证书或工作台更换后", systemImage: "info.circle")
                    .font(.caption.weight(.semibold))
                Text("请在 iPad 上安装电脑端新提供的本地 CA 证书，并在“设置 → 通用 → 关于本机 → 证书信任设置”中开启完全信任；然后断开并忘记旧连接，用电脑端新生成的 8 位配对码重新配对。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)

            HStack {
                Spacer(minLength: 0)
                Button(role: .destructive) {
                    showForgetDialog = true
                } label: {
                    Label("断开并忘记此电脑", systemImage: "rectangle.badge.minus")
                }
                .buttonStyle(.bordered)
                .tint(.red)
            }
        }
    }

    // MARK: - AI usage

    private func usageSection(_ usage: JSON) -> some View {
        let day = asJSON(usage["day"])
        let month = asJSON(usage["month"])
        let unknown = asInt(month["unknown"])
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "AI 用量与费用",
                subtitle: "由电脑端按已配置的单价估算",
                icon: "chart.bar.fill"
            )
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                StatTile(
                    title: "今日 Token",
                    value: "\(numberText(day["tokens"])) tokens",
                    caption: "估算费用 ¥\(numberText(day["cost"], digits: 4))",
                    icon: "bolt.fill",
                    tint: Palette.accent
                )
                StatTile(
                    title: "本月 Token",
                    value: "\(numberText(month["tokens"])) tokens",
                    caption: "估算费用 ¥\(numberText(month["cost"], digits: 4))",
                    icon: "calendar",
                    tint: Palette.warm
                )
            }
            if unknown > 0 {
                Label("本月有 \(unknown) 次 AI 调用尚未计价，费用与预算判断可能偏保守。", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.warm)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Token 用量与费用来自电脑端统计。只有在费用确认提示中选择“继续并确认”后，AI 请求才会发出并计入用量。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    // MARK: - Model settings

    private func modelSection(_ cfg: JSON) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "模型与预算",
                subtitle: "API 密钥只保存在电脑端",
                icon: "cpu"
            )
            if cfg.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("模型配置由电脑端管理")
                        .font(.subheadline.weight(.semibold))
                    Text("为了保护 API 密钥，已配对的 iPad 只能读取本机用量，不能读取或修改接口地址、模型名称、密钥与预算上限。请在电脑工作台的“设置”中调整这些选项。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .card()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    InfoRow(label: "模型", value: textOrDash(asString(cfg["model"])))
                    InfoRow(label: "接口地址", value: textOrDash(asString(cfg["base"])))
                    InfoRow(label: "API 密钥", value: asBool(cfg["configured"]) ? "已配置" : "未配置")
                    InfoRow(label: "月预算", value: asNumber(cfg["budget"]) == nil ? "未设置" : "¥\(numberText(cfg["budget"], digits: 2))")
                    InfoRow(label: "日预算", value: asNumber(cfg["day_budget"]) == nil ? "未设置" : "¥\(numberText(cfg["day_budget"], digits: 2))")
                }
                .card()
                Text("这里仅展示电脑端当前的配置；密钥不会传到 iPad。修改请使用电脑工作台。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "关于此客户端", subtitle: "原生 iPad 体验", icon: "ipad.and.iphone")
            VStack(alignment: .leading, spacing: 12) {
                InfoRow(label: "客户端", value: "云上江江 \(appVersion)")
                InfoRow(label: "界面框架", value: "SwiftUI（原生控件，不加载网页）")
                InfoRow(label: "系统支持", value: "iPadOS 16.0 及以上的 iPad 与 iPhone")
                if let devices = asNumber(model.statusSnapshot["devices"]) {
                    InfoRow(label: "已配对设备", value: "\(Int(devices)) 台（由电脑端统计）")
                }
            }
            .card()
            Text("这个版本已经不再内嵌浏览器或网页工作台。公告、校历、个人档案、简历工坊与 AI 对话都由原生页面直接调用电脑工作台的 JSON 接口呈现。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version)（\(build)）"
    }

    // MARK: - Loading

    @MainActor
    private func load() async {
        if refreshing { return }
        refreshing = true
        if data == nil { loading = true }
        defer {
            refreshing = false
            loading = false
        }
        do {
            let value = try await model.call("settings", [:], timeout: 20)
            data = asJSON(value)
            errorText = ""
        } catch let apiError as APIError {
            errorText = apiError.message
        } catch {
            errorText = errorMessage(error)
        }
    }
}
