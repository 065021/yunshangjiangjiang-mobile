import SwiftUI

enum AppRoute: String, CaseIterable, Identifiable, Hashable {
    case home, official, planner, personal, resume, assistant, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "总览"
        case .official: return "官方信息"
        case .planner: return "日程与校历"
        case .personal: return "个人档案"
        case .resume: return "简历工坊"
        case .assistant: return "AI 助手"
        case .settings: return "连接与设置"
        }
    }

    var subtitle: String {
        switch self {
        case .home: return "今日一览"
        case .official: return "通知 · 政策 · 简报"
        case .planner: return "日历 · 提醒 · ICS"
        case .personal: return "材料 · 绩点 · 推免测算"
        case .resume: return "生成草稿并导出"
        case .assistant: return "基于你的校园资料"
        case .settings: return "本机与工作台"
        }
    }

    var icon: String {
        switch self {
        case .home: return "square.grid.2x2.fill"
        case .official: return "newspaper.fill"
        case .planner: return "calendar"
        case .personal: return "person.crop.circle.fill"
        case .resume: return "doc.text.fill"
        case .assistant: return "sparkles"
        case .settings: return "gearshape.fill"
        }
    }

    var tint: Color {
        switch self {
        case .home: return Palette.accent
        case .official: return Color(red: 0.13, green: 0.36, blue: 0.62)
        case .planner: return Color(red: 0.72, green: 0.38, blue: 0.16)
        case .personal: return Color(red: 0.42, green: 0.29, blue: 0.62)
        case .resume: return Color(red: 0.14, green: 0.48, blue: 0.48)
        case .assistant: return Color(red: 0.62, green: 0.32, blue: 0.56)
        case .settings: return Color.secondary
        }
    }
}

/// The native iPad shell: a persistent sidebar and a detail column. Every destination is a
/// SwiftUI screen backed by the JSON API; no WKWebView or remote page is loaded.
struct MainShellView: View {
    @EnvironmentObject private var model: SessionModel
    @State private var route: AppRoute? = .home
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var selection: Binding<AppRoute?> {
        Binding(
            get: { route ?? .home },
            set: { newValue in
                if let newValue { route = newValue }
            }
        )
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 248, ideal: 286, max: 330)
        } detail: {
            NavigationStack {
                currentDetail
            }
            .id(route ?? .home)
        }
        .navigationSplitViewStyle(.balanced)
        .tint(Palette.accent)
        .alert("需要确认费用", isPresented: Binding(
            get: { model.approvalPrompt != nil },
            set: { _ in }
        )) {
            Button("取消", role: .cancel) { model.resolveApproval(false) }
            Button("继续并确认") { model.resolveApproval(true) }
        } message: {
            Text(model.approvalPrompt?.detail ?? "")
        }
    }

    private var sidebar: some View {
        ZStack {
            Color(red: 0.945, green: 0.955, blue: 0.94).ignoresSafeArea()
            List(selection: selection) {
                Section {
                    ForEach(AppRoute.allCases) { item in
                        NavigationLink(value: item) {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(item.tint.opacity(0.13))
                                        .frame(width: 34, height: 34)
                                    Image(systemName: item.icon)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(item.tint)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    Text(item.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                } header: {
                    Text("我的工作台")
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("云上江江")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            connectionFooter
        }
    }

    private var connectionFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(red: 0.16, green: 0.62, blue: 0.36))
                    .frame(width: 8, height: 8)
                Text("工作台在线")
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                Image(systemName: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(model.address?.url.host ?? "局域网 HTTPS")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("原生界面 · 不加载网页")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private var currentDetail: some View {
        switch route ?? .home {
        case .home: HomeView()
        case .official: OfficialView()
        case .planner: PlannerView()
        case .personal: PersonalView()
        case .resume: ResumeView()
        case .assistant: AssistantView()
        case .settings: SettingsView()
        }
    }
}
