import SwiftUI

/// Native dashboard built from the `status` JSON returned by the workbench.
struct HomeView: View {
    @EnvironmentObject private var model: SessionModel
    @State private var snapshot: JSON = [:]
    @State private var loading = true
    @State private var error: String?
    @State private var lastUpdated: Date?

    private var folder: JSON { asJSON(snapshot["folder"]) }
    private var vector: JSON { asJSON(snapshot["vec"]) }
    private var sync: JSON { asJSON(snapshot["sync"]) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if loading && snapshot.isEmpty {
                    LoadingStateView(text: "正在读取工作台状态…")
                        .frame(maxWidth: .infinity, minHeight: 420)
                } else if let error, snapshot.isEmpty {
                    ErrorBanner(message: error) { Task { await load(showLoading: true) } }
                        .padding(.top, 30)
                } else {
                    welcome
                    if let error {
                        ErrorBanner(message: error) { Task { await load(showLoading: true) } }
                    }
                    statGrid
                    quickLinks
                    syncCard
                    if !alertLines.isEmpty { alertsCard }
                    if !logLines.isEmpty { logsCard }
                }
            }
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 10)
            .padding(.bottom, 44)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("总览")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await load(showLoading: true) }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(loading)
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    // MARK: - Data

    private func load(showLoading: Bool = false) async {
        if showLoading { loading = true }
        do {
            let value = try await model.call("status", timeout: 20)
            snapshot = asJSON(value)
            lastUpdated = Date()
            error = nil
        } catch let apiError as APIError {
            error = apiError.message
        } catch let err {
            error = errorMessage(err)
        }
        loading = false
    }

    private var logLines: [String] {
        let values = asArray(snapshot["logs"])
        return values.suffix(4).compactMap { value in
            if let line = value as? String, !line.isEmpty { return line }
            return nil
        }
    }

    private var alertLines: [String] {
        asArray(snapshot["alerts"]).compactMap { item in
            if let string = item as? String {
                return string.isEmpty ? nil : string
            }
            let dictionary = asJSON(item)
            let title = asString(dictionary["title"])
            return title.isEmpty ? nil : title
        }
    }

    private var syncProgress: Double? {
        let total = asInt(sync["total"])
        guard total > 0 else { return nil }
        let done = asInt(sync["done"])
        return min(max(Double(done) / Double(total), 0), 1)
    }

    private var syncStage: String {
        let stage = asString(sync["stage"])
        if !stage.isEmpty { return stage }
        return asBool(sync["running"]) ? "正在处理资料…" : "等待新的同步任务"
    }

    // MARK: - Sections

    private var welcome: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("你好，同学")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                Text("\(CampusDate.todayLabel()) · 你的个人校园工作台")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(red: 0.16, green: 0.62, blue: 0.36))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text("工作台在线")
                        .font(.caption.weight(.semibold))
                    Text(lastUpdated.map { "更新于 " + CampusDate.hm(CampusDate.timeKey($0)) } ?? "已连接")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Palette.card, in: Capsule())
            .overlay(Capsule().stroke(Palette.accent.opacity(0.12), lineWidth: 1))
        }
    }

    private var statGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 205, maximum: 330), spacing: 16)], spacing: 16) {
            StatTile(title: "本地资料", value: "\(asInt(folder["count"]))",
                     caption: "份已缓存 · \(asInt(folder["posts"])) 条帖子", icon: "folder.fill", tint: Palette.accent)
            StatTile(title: "语义索引", value: "\(asInt(vector["indexed"]))",
                     caption: asString(vector["label"]).isEmpty ? "已建立向量的资料" : asString(vector["label"]),
                     icon: "square.stack.3d.up.fill", tint: Color(red: 0.20, green: 0.40, blue: 0.68))
            StatTile(title: "待处理", value: "\(asInt(snapshot["waiting"]))",
                     caption: "待整理或等待同步", icon: "tray.and.arrow.down.fill", tint: Color(red: 0.76, green: 0.43, blue: 0.16))
            StatTile(title: "本地占用", value: bytesText(asNumber(snapshot["size"])),
                     caption: "工作台在本机保存的数据", icon: "internaldrive.fill", tint: Color(red: 0.46, green: 0.33, blue: 0.64))
        }
    }

    private func bytesText(_ value: Double?) -> String {
        guard let value, value > 0 else { return "0 MB" }
        return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
    }

    private var quickLinks: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "常用入口", subtitle: "直接打开原生页面", icon: "square.grid.2x2")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 235, maximum: 420), spacing: 14)], spacing: 14) {
                NavigationLink { OfficialView() } label: {
                    QuickLinkCard(title: "官方信息", subtitle: "通知、政策与今日简报", icon: "newspaper.fill", tint: AppRoute.official.tint)
                }
                .buttonStyle(.plain)
                NavigationLink { PlannerView() } label: {
                    QuickLinkCard(title: "日历与校历", subtitle: "查看日程、添加提醒", icon: "calendar", tint: AppRoute.planner.tint)
                }
                .buttonStyle(.plain)
                NavigationLink { AssistantView() } label: {
                    QuickLinkCard(title: "问问 AI 助手", subtitle: "基于校园资料回答问题", icon: "sparkles", tint: AppRoute.assistant.tint)
                }
                .buttonStyle(.plain)
                NavigationLink { ResumeView() } label: {
                    QuickLinkCard(title: "简历工坊", subtitle: "生成草稿并导出 PDF / DOCX", icon: "doc.text.fill", tint: AppRoute.resume.tint)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeading(title: "资料同步", subtitle: syncStage, icon: "arrow.triangle.2.circlepath")
            if let progress = syncProgress {
                ProgressView(value: progress)
                    .tint(Palette.accent)
                Text("\(asInt(sync["done"])) / \(asInt(sync["total"]))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                SyncMetric(label: "新增", value: asInt(sync["new"]), tint: Palette.accent)
                SyncMetric(label: "更新", value: asInt(sync["updated"]), tint: Color(red: 0.20, green: 0.40, blue: 0.68))
                SyncMetric(label: "失败", value: asInt(sync["failed"]), tint: Color(red: 0.72, green: 0.26, blue: 0.22))
                SyncMetric(label: "排队", value: asInt(snapshot["queued"]), tint: Color(red: 0.50, green: 0.44, blue: 0.32))
                Spacer(minLength: 0)
            }
            let last = asNumber(snapshot["last"])
            if let last, last > 0 {
                Text("上次同步：" + DateFormatter.localizedString(from: Date(timeIntervalSince1970: last), dateStyle: .medium, timeStyle: .short))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if asBool(sync["running"]) {
                Label(asString(sync["speed"]).isEmpty ? "正在后台同步资料" : "速度：" + asString(sync["speed"]), systemImage: "bolt.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.accent)
            }
        }
        .card(padding: 22)
    }

    private var alertsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "提醒", subtitle: "需要留意的事项", icon: "bell.badge.fill")
            ForEach(Array(alertLines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "bell.fill")
                        .font(.caption)
                        .foregroundStyle(Palette.warm)
                    Text(line)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            NavigationLink {
                PlannerView()
            } label: {
                Label("打开日程与校历", systemImage: "arrow.right")
            }
            .font(.subheadline.weight(.semibold))
        }
        .card(padding: 22)
    }

    private var logsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "最近日志", subtitle: "工作台运行记录", icon: "list.bullet.rectangle")
            ForEach(Array(logLines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .card(padding: 22)
    }
}

private struct SyncMetric: View {
    let label: String
    let value: Int
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(value)")
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(tint)
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 58, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

private struct QuickLinkCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.accent.opacity(0.07), lineWidth: 1))
    }
}
