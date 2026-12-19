import SwiftUI

private enum OfficialTab: String, CaseIterable, Identifiable {
    case daily = "今日简报"
    case search = "搜索"
    case sources = "订阅源"

    var id: String { rawValue }
}

private struct ArticleSelection: Identifiable {
    let id = UUID()
    let item: JSON
}

/// Native official information library: daily digest, full-text search, subscribed sources and a
/// reader for original documents. Every list and article is rendered by SwiftUI from JSON.
struct OfficialView: View {
    @EnvironmentObject private var model: SessionModel
    @State private var tab: OfficialTab = .daily

    @State private var daily: JSON = [:]
    @State private var loadingDaily = true
    @State private var refreshingDaily = false
    @State private var dailyError: String?

    @State private var sources: [JSON] = []
    @State private var loadingSources = true
    @State private var sourcesRunning = false
    @State private var syncing = false
    @State private var sourcesError: String?

    @State private var term = ""
    @State private var searchSource = ""
    @State private var result: JSON = [:]
    @State private var page = 1
    @State private var searching = false
    @State private var searchError: String?
    @State private var didSearch = false

    @State private var selectedArticle: ArticleSelection?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                pageHeader
                Picker("视图", selection: $tab) {
                    ForEach(OfficialTab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 540)

                switch tab {
                case .daily: dailySection
                case .search: searchSection
                case .sources: sourcesSection
                }
            }
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 10)
            .padding(.bottom, 44)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("官方信息")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await refreshCurrent() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(currentBusy)
            }
        }
        .task {
            await loadSources()
            await loadDaily()
        }
        .onChange(of: tab) { newTab in
            switch newTab {
            case .search:
                if !didSearch { Task { await search(page: 1, append: false) } }
            case .sources:
                Task { await loadSources() }
            case .daily:
                if daily.isEmpty { Task { await loadDaily() } }
            }
        }
        .sheet(item: $selectedArticle) { selection in
            OfficialDetailSheet(item: selection.item)
                .environmentObject(model)
        }
    }

    private var currentBusy: Bool {
        if refreshingDaily || syncing { return true }
        switch tab {
        case .daily: return loadingDaily
        case .search: return searching
        case .sources: return loadingSources
        }
    }

    // MARK: - Header

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("官方信息库")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("校务通知、政策文件与历史版本，原生阅读更清晰。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button {
                Task { await syncAll() }
            } label: {
                HStack(spacing: 7) {
                    if syncing || sourcesRunning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(syncing ? "正在同步…" : "同步全部")
                }
            }
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(syncing || asBoolFromSourcesRunning)
        }
    }

    // MARK: - Daily

    @ViewBuilder
    private var dailySection: some View {
        if loadingDaily && daily.isEmpty {
            LoadingStateView(text: "正在读取今日简报…")
                .card(padding: 26)
        } else if let dailyError, daily.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ErrorBanner(message: dailyError) { Task { await loadDaily(refresh: true) } }
                Button("重新读取今日简报") { Task { await loadDaily() } }
                    .buttonStyle(SecondaryActionButtonStyle())
            }
        } else if daily.isEmpty {
            EmptyStateView(icon: "newspaper", title: "还没有今日简报",
                           message: "点击右上角刷新，抓取近七天通知与今日修订。")
                .card(padding: 26)
        } else {
            dailySummaryCard
            if let dailyError {
                ErrorBanner(message: dailyError) { Task { await loadDaily(refresh: true) } }
            }
            let items = asDictArray(daily["items"])
            if items.isEmpty {
                EmptyStateView(icon: "newspaper", title: "今天暂未发现新内容",
                               message: "可以点击右上角刷新，或查看订阅源是否已启用。")
                    .card(padding: 26)
            } else {
                HStack(spacing: 8) {
                    Text("近七天及今日修订")
                        .font(.system(.headline, design: .rounded))
                    Text("\(items.count) 条")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                LazyVStack(spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Button {
                            selectedArticle = ArticleSelection(item: item)
                        } label: {
                            ArticleRow(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var dailySummaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.accent.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("今日简报")
                        .font(.system(.title3, design: .rounded).weight(.bold))
                    Text("\(asString(daily["date"]).isEmpty ? CampusDate.dayKey() : asString(daily["date"])) · 近七天通知与修订")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                Pill(text: asBool(daily["complete"]) ? "已生成" : "基础数据已就绪",
                     color: asBool(daily["complete"]) ? Palette.accent : Palette.warm)
            }
            let text = asString(daily["text"])
            if text.isEmpty {
                Text("今日简报暂无摘要内容。点击刷新或稍后再试。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Divider()
                Text(text)
                    .font(.system(.subheadline))
                    .lineSpacing(4)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if refreshingDaily {
                    ProgressView().controlSize(.small)
                    Text("正在刷新今日简报…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await loadDaily(refresh: true) }
                } label: {
                    Label("刷新今日简报", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryActionButtonStyle())
                .disabled(refreshingDaily || loadingDaily)
            }
        }
        .card(padding: 22)
    }

    // MARK: - Search

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Palette.accent)
                    TextField("搜索通知、政策、招聘、校历…", text: $term)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { Task { await search(page: 1, append: false) } }
                    if !term.isEmpty {
                        Button {
                            term = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空关键词")
                    }
                }
                .padding(14)
                .background(Palette.field)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                HStack(spacing: 12) {
                    Picker("订阅来源", selection: $searchSource) {
                        Text("全部来源").tag("")
                        ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                            Text(asString(source["name"]).isEmpty ? asString(source["id"]) : asString(source["name"]))
                                .tag(asString(source["id"]))
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: searchSource) { _ in
                        Task { await search(page: 1, append: false) }
                    }
                    Spacer(minLength: 0)
                    Button {
                        Task { await search(page: 1, append: false) }
                    } label: {
                        HStack(spacing: 6) {
                            if searching { ProgressView().controlSize(.small).tint(.white) }
                            Text("搜索")
                        }
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(searching)
                }
            }
            .card(padding: 20)

            if searching && asDictArray(result["items"]).isEmpty {
                LoadingStateView(text: "正在搜索官方信息库…")
                    .card(padding: 26)
            } else if let searchError {
                ErrorBanner(message: searchError) { Task { await search(page: page, append: false) } }
            } else if asDictArray(result["items"]).isEmpty {
                EmptyStateView(icon: "doc.text.magnifyingglass", title: didSearch ? "没有找到匹配内容" : "搜索官方信息",
                               message: didSearch ? "换一个关键词，或选择其他订阅来源再试。" : "输入关键词后搜索，也可以直接查看全部已同步资料。")
                    .card(padding: 26)
            } else {
                let items = asDictArray(result["items"])
                HStack {
                    Text("搜索结果")
                        .font(.system(.headline, design: .rounded))
                    Text("共 \(asInt(result["total"])) 条")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                LazyVStack(spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Button {
                            selectedArticle = ArticleSelection(item: item)
                        } label: {
                            ArticleRow(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if items.count < asInt(result["total"]) {
                    HStack {
                        Spacer()
                        Button {
                            Task { await search(page: page + 1, append: true) }
                        } label: {
                            HStack(spacing: 6) {
                                if searching { ProgressView().controlSize(.small) }
                                Text(searching ? "正在加载…" : "加载更多")
                            }
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                        .disabled(searching)
                        Spacer()
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    // MARK: - Sources

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if loadingSources && sources.isEmpty {
                LoadingStateView(text: "正在读取订阅来源…")
                    .card(padding: 26)
            } else if let sourcesError, sources.isEmpty {
                ErrorBanner(message: sourcesError) { Task { await loadSources() } }
            } else {
                sourcesSummaryCard
                if let sourcesError {
                    ErrorBanner(message: sourcesError) { Task { await loadSources() } }
                }
                LazyVStack(spacing: 10) {
                    ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                        SourceRow(source: source)
                    }
                }
            }
        }
    }

    private var sourcesSummaryCard: some View {
        let enabled = sources.filter { asBool($0["enabled"]) }.count
        let total = sources.reduce(0) { $0 + asInt($1["count"]) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                StatTile(title: "已启用来源", value: "\(enabled) / \(sources.count)", caption: "订阅中的官方站点",
                         icon: "dot.radiowaves.left.and.right", tint: Palette.accent)
                StatTile(title: "已收录资料", value: "\(total)", caption: "全部来源的文档总数",
                         icon: "books.vertical.fill", tint: Color(red: 0.20, green: 0.40, blue: 0.68))
            }
            HStack(spacing: 10) {
                Text(sourcesRunning ? "同步任务正在运行" : "同步任务当前空闲")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await loadSources() }
                } label: {
                    Label("刷新状态", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryActionButtonStyle())
                .disabled(loadingSources)
            }
        }
        .card(padding: 22)
    }

    // MARK: - Data loading

    private func loadDaily(refresh: Bool = false) async {
        if loadingDaily && !daily.isEmpty { return }
        if refresh {
            refreshingDaily = true
        } else {
            loadingDaily = true
        }
        dailyError = nil
        do {
            var body: JSON = ["date": CampusDate.dayKey()]
            if refresh { body["refresh"] = true }
            let value = try await model.call("official_daily", body, timeout: refresh ? 240 : 45)
            daily = asJSON(value)
        } catch let apiError as APIError {
            dailyError = apiError.message
        } catch {
            dailyError = errorMessage(error)
        }
        loadingDaily = false
        refreshingDaily = false
    }

    private func loadSources() async {
        loadingSources = true
        sourcesError = nil
        do {
            let value = try await model.call("official_sources", timeout: 30)
            let object = asJSON(value)
            sources = asDictArray(object["sources"])
            sourcesRunning = asBool(object["running"])
        } catch let apiError as APIError {
            sourcesError = apiError.message
        } catch {
            sourcesError = errorMessage(error)
        }
        loadingSources = false
    }

    private func syncAll() async {
        guard !syncing else { return }
        syncing = true
        sourcesError = nil
        do {
            let value = try await model.call("official_sync", timeout: 300)
            let object = asJSON(value)
            if object["sources"] != nil {
                sources = asDictArray(object["sources"])
                sourcesRunning = asBool(object["running"])
            } else {
                await loadSources()
            }
        } catch let apiError as APIError {
            sourcesError = apiError.message
        } catch {
            sourcesError = errorMessage(error)
        }
        syncing = false
    }

    private func search(page requestedPage: Int, append: Bool) async {
        guard !searching else { return }
        searching = true
        searchError = nil
        didSearch = true
        do {
            var body: JSON = ["term": trimmed(term), "page": requestedPage, "size": 20]
            if !searchSource.isEmpty { body["source"] = searchSource }
            let value = try await model.call("official_search", body, timeout: 45)
            let object = asJSON(value)
            if append {
                var merged = asDictArray(result["items"])
                merged.append(contentsOf: asDictArray(object["items"]))
                var combined = object
                combined["items"] = merged
                result = combined
            } else {
                result = object
            }
            page = requestedPage
        } catch let apiError as APIError {
            searchError = apiError.message
        } catch {
            searchError = errorMessage(error)
        }
        searching = false
    }

    private func refreshCurrent() async {
        switch tab {
        case .daily: await loadDaily(refresh: true)
        case .search: await search(page: 1, append: false)
        case .sources: await loadSources()
        }
    }
}

// MARK: - Rows

private struct ArticleRow: View {
    let item: JSON

    private var sourceName: String {
        let name = asString(item["name"])
        return name.isEmpty ? asString(item["source"]) : name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                if !asString(item["category"]).isEmpty {
                    Pill(text: asString(item["category"]), color: AppRoute.official.tint)
                }
                Text(sourceName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !asString(item["date"]).isEmpty {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text(asString(item["date"]))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                let version = asInt(item["version"])
                if version > 1 {
                    Pill(text: "第 \(version) 版", color: Palette.warm)
                }
            }
            Text(asString(item["title"]).isEmpty ? "（无标题）" : asString(item["title"]))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            let summary = asString(item["summary"])
            if !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Palette.accent.opacity(0.07), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(16)
        }
    }
}

private struct SourceRow: View {
    let source: JSON

    var body: some View {
        let enabled = asBool(source["enabled"])
        let status = asString(source["status"])
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: enabled ? "checkmark.circle.fill" : "pause.circle.fill")
                    .foregroundStyle(enabled ? Palette.accent : .secondary)
                Text(asString(source["name"]).isEmpty ? asString(source["id"]) : asString(source["name"]))
                    .font(.system(.headline, design: .rounded))
                Spacer(minLength: 6)
                Pill(text: enabled ? "已启用" : "已停用", color: enabled ? Palette.accent : .secondary)
            }
            if !asString(source["url"]).isEmpty {
                Text(asString(source["url"]))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack(spacing: 14) {
                Label("\(asInt(source["count"])) 份资料", systemImage: "doc.text")
                if !status.isEmpty {
                    Label(status == "running" ? "同步中" : status, systemImage: status == "running" ? "arrow.triangle.2.circlepath" : "info.circle")
                }
                if !asString(source["last"]).isEmpty {
                    Label(asString(source["last"]), systemImage: "clock")
                }
                Spacer(minLength: 0)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Palette.accent.opacity(0.07), lineWidth: 1))
    }
}

// MARK: - Detail reader

struct OfficialDetailSheet: View {
    @EnvironmentObject private var model: SessionModel
    @Environment(\.dismiss) private var dismiss
    let item: JSON

    @State private var detail: JSON = [:]
    @State private var loading = true
    @State private var error: String?

    private var title: String {
        let value = asString(detail["title"])
        return value.isEmpty ? asString(item["title"]) : value
    }

    private var sourceLine: String {
        let name = asString(detail["name"])
        let pieces = [name, asString(detail["date"])].filter { !$0.isEmpty }
        return pieces.joined(separator: " · ")
    }

    private var articleText: String {
        let full = asString(detail["text"])
        let summary = asString(detail["summary"])
        return full.isEmpty ? summary : full
    }

    private var attachmentTexts: [String] {
        asArray(detail["attachments"]).compactMap { value in
            if let string = value as? String {
                return string.isEmpty ? nil : string
            }
            let dictionary = asJSON(value)
            let name = asString(dictionary["name"])
            let url = asString(dictionary["url"])
            if name.isEmpty && url.isEmpty { return nil }
            if name.isEmpty { return url }
            if url.isEmpty { return name }
            return name + "\n" + url
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerCard
                    if let error {
                        ErrorBanner(message: error) { Task { await load() } }
                    }
                    if loading {
                        LoadingStateView(text: "正在读取原文…")
                            .card(padding: 26)
                    } else if error == nil {
                        if !attachmentTexts.isEmpty { attachmentsCard }
                        textCard
                        versionCard
                    }
                }
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(26)
            }
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle("官方文件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if !asString(detail["category"]).isEmpty || !asString(item["category"]).isEmpty {
                    Pill(text: asString(detail["category"]).isEmpty ? asString(item["category"]) : asString(detail["category"]),
                         color: AppRoute.official.tint)
                }
                Spacer(minLength: 0)
                let urlString = asString(detail["url"]).isEmpty ? asString(item["url"]) : asString(detail["url"])
                if let url = safeURL(urlString) {
                    Link(destination: url) {
                        Label("查看原文", systemImage: "safari")
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            Text(title.isEmpty ? "官方文件" : title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            if !sourceLine.isEmpty {
                Label(sourceLine, systemImage: "building.columns")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text("文章由工作台从官方来源同步，内容仅作信息查阅。")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .card(padding: 22)
    }

    private var textCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "原文内容", subtitle: "支持选择与复制文字", icon: "doc.text")
            if articleText.isEmpty {
                Text("这份文件没有可展示的正文，请查看附件或原文链接。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text(articleText)
                    .font(.system(size: 16))
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .card(padding: 22)
    }

    private var attachmentsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "附件", subtitle: "来自官方原文的附件信息", icon: "paperclip")
            ForEach(Array(attachmentTexts.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 22)
    }

    private var versionCard: some View {
        let versions = asDictArray(detail["versions"])
        return Group {
            if versions.count > 1 {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "历史版本", subtitle: "共 \(versions.count) 个版本", icon: "clock.arrow.circlepath")
                    ForEach(Array(versions.enumerated()), id: \.offset) { _, version in
                        HStack(spacing: 10) {
                            Image(systemName: asInt(version["version"]) == asInt(detail["version"]) ? "largecircle.fill.circle" : "circle")
                                .font(.caption)
                                .foregroundStyle(Palette.accent)
                            Text("第 \(asInt(version["version"])) 版")
                                .font(.subheadline)
                            Spacer(minLength: 4)
                            Text(asString(version["changed"]))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text("历史版本仅记录修订时间与版本号；当前展示的是原文快照。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .card(padding: 22)
            }
        }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            var body: JSON = ["id": asString(item["id"])]
            if item["version"] != nil { body["version"] = item["version"] }
            let value = try await model.call("official_detail", body, timeout: 45)
            detail = asJSON(value)
        } catch let apiError as APIError {
            error = apiError.message
        } catch {
            error = errorMessage(error)
        }
        loading = false
    }
}
