import SwiftUI

/// Native month calendar, private schedule editor and official school calendar, all backed
/// by the existing planner API. Nothing on this screen is rendered from HTML.
struct PlannerView: View {
    @EnvironmentObject private var model: SessionModel

    @State private var status: JSON = [:]
    @State private var loading = true
    @State private var error: String?
    @State private var selectedDay: String = CampusDate.dayKey()
    @State private var viewMonth: Date = CampusDate.startOfMonth(Date())
    @State private var didPickInitialDay = false
    @State private var draft: EventDraft?
    @State private var parseText = ""
    @State private var parsing = false
    @State private var parseWarnings: [String] = []
    @State private var exporting = false
    @State private var syncing = false

    private struct EventDraft: Identifiable {
        let id = UUID()
        let event: JSON
    }

    private var revision: Int { asInt(status["revision"]) }
    private var personalEvents: [JSON] { asDictArray(status["events"]) }
    private var alerts: [JSON] { asDictArray(status["alerts"]) }
    private var officialItems: [JSON] { asDictArray(status["official"]) }
    private var selectedEvents: [JSON] {
        personalEvents
            .filter { !asBool($0["dismissed"]) && CampusDate.eventOccursOn($0, day: selectedDay) }
            .sorted { asString($0["start"]) < asString($1["start"]) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if loading && status.isEmpty {
                    LoadingStateView(text: "正在读取日程与校历…")
                        .frame(maxWidth: .infinity, minHeight: 420)
                } else if let error, status.isEmpty {
                    ErrorBanner(message: error) { Task { await load(showLoading: true) } }
                        .padding(.top, 30)
                } else {
                    if let error {
                        ErrorBanner(message: error) { Task { await load(showLoading: true) } }
                    }
                    calendarCard
                    dayCard
                    quickAddCard
                    if !alerts.isEmpty { alertsCard }
                    officialCalendarCard
                }
            }
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 10)
            .padding(.bottom, 44)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("日程与校历")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    Task { await exportICS() }
                } label: {
                    Label("导出 ICS", systemImage: "square.and.arrow.up")
                }
                .disabled(exporting || syncing)
                Button {
                    openNew(for: selectedDay)
                } label: {
                    Label("新建日程", systemImage: "plus")
                }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $draft) { item in
            EventEditorSheet(event: item.event, revision: revision) {
                await load()
            }
            .environmentObject(model)
        }
    }

    // MARK: - Data

    private func load(showLoading: Bool = false) async {
        if showLoading { loading = true }
        do {
            let value = try await model.call("planner_status")
            status = asJSON(value)
            if !didPickInitialDay {
                selectedDay = CampusDate.dayKey()
                viewMonth = CampusDate.startOfMonth(Date())
                didPickInitialDay = true
            }
            error = nil
        } catch let apiError as APIError {
            error = apiError.message
        } catch let err {
            error = errorMessage(err)
        }
        loading = false
    }

    private func openNew(for day: String) {
        let seed: JSON = [
            "title": "",
            "start": day,
            "all_day": true,
            "reminder_minutes": 30
        ]
        draft = EventDraft(event: seed)
    }

    private func openEditor(_ event: JSON) {
        draft = EventDraft(event: event)
    }

    private func exportICS() async {
        guard !exporting else { return }
        exporting = true
        defer { exporting = false }
        do {
            let value = try await model.call("planner_ics")
            let object = asJSON(value)
            let content = asString(object["content"])
            guard !content.isEmpty else {
                error = "工作台没有返回可导出的日历内容。"
                return
            }
            let filename = asString(object["filename"]).isEmpty ? "ujs-calendar.ics" : asString(object["filename"])
            model.share(data: Data(content.utf8), filename: filename)
        } catch let apiError as APIError {
            error = apiError.message
        } catch let err {
            error = errorMessage(err)
        }
    }

    private func syncOfficial() async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            _ = try await model.call("planner_sync", [:], timeout: 180)
            await load()
        } catch let apiError as APIError {
            error = apiError.message
        } catch let err {
            error = errorMessage(err)
        }
    }

    private func parseNatural() async {
        let text = trimmed(parseText)
        guard !text.isEmpty, !parsing else { return }
        parsing = true
        defer { parsing = false }
        do {
            let value = try await model.call("planner_parse", ["text": text])
            let object = asJSON(value)
            let event = asJSON(object["event"])
            parseWarnings = asArray(object["warnings"]).compactMap { $0 as? String }
            if event.isEmpty {
                error = "没有识别出日程，请换一种说法或直接新建日程。"
                return
            }
            parseText = ""
            draft = EventDraft(event: event)
        } catch let apiError as APIError {
            error = apiError.message
        } catch let err {
            error = errorMessage(err)
        }
    }

    // MARK: - Calendar

    private var calendarCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    viewMonth = CampusDate.addingMonths(viewMonth, -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 34, height: 34)
                        .background(Palette.field, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上个月")

                Text(CampusDate.monthTitle(viewMonth))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Spacer(minLength: 8)
                Button("回到今天") {
                    viewMonth = CampusDate.startOfMonth(Date())
                    selectedDay = CampusDate.dayKey()
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Palette.accentSoft, in: Capsule())
                Button {
                    viewMonth = CampusDate.addingMonths(viewMonth, 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 34, height: 34)
                        .background(Palette.field, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下个月")
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 36), spacing: 6), count: 7), spacing: 8) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { symbol in
                    Text(symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(Array(CampusDate.monthGrid(viewMonth).enumerated()), id: \.offset) { item in
                    if let date = item.element {
                        dayCell(date: date)
                    } else {
                        Color.clear.frame(height: 58)
                    }
                }
            }
        }
        .card(padding: 20)
    }

    private func dayCell(date: Date) -> some View {
        let key = CampusDate.dayKey(date)
        let isSelected = key == selectedDay
        let isToday = key == CampusDate.dayKey()
        let dayEvents = personalEvents.filter { !asBool($0["dismissed"]) && CampusDate.eventOccursOn($0, day: key) }
        let count = min(dayEvents.count, 3)
        return Button {
            selectedDay = key
        } label: {
            VStack(spacing: 4) {
                Text("\(CampusDate.calendar.component(.day, from: date))")
                    .font(.system(size: 16, weight: isSelected || isToday ? .bold : .regular, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Palette.accent : Color.primary))
                HStack(spacing: 3) {
                    ForEach(0..<count, id: \.self) { _ in
                        Circle()
                            .fill(isSelected ? Color.white : Palette.accent)
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Palette.accent : (isToday ? Palette.accentSoft : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isToday && !isSelected ? Palette.accent.opacity(0.55) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(CampusDate.monthDay(key))，\(dayEvents.count) 个日程")
    }

    private var dayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                SectionHeading(title: "\(CampusDate.prettyDay(selectedDay)) 的日程",
                               subtitle: selectedEvents.isEmpty ? "点选日期查看或添加安排" : "共 \(selectedEvents.count) 项",
                               icon: "list.bullet.rectangle.portrait")
                Spacer(minLength: 8)
                Button {
                    openNew(for: selectedDay)
                } label: {
                    Label("添加", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }

            if selectedEvents.isEmpty {
                EmptyStateView(icon: "calendar.badge.plus",
                               title: "这一天还没有日程",
                               message: "点击“添加”新建，或在下方用一句话创建日程。")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(selectedEvents.enumerated()), id: \.offset) { item in
                        eventRow(item.element)
                    }
                }
            }
        }
        .card(padding: 20)
    }

    private func eventRow(_ event: JSON) -> some View {
        let isAllDay = asBool(event["all_day"])
        let color = isAllDay ? Palette.warm : Palette.accent
        let reminder = asInt(event["reminder_minutes"])
        let place = asString(event["location"])
        return Button {
            openEditor(event)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(color)
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(CampusDate.eventTimeText(event))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(color)
                        Spacer(minLength: 6)
                        if reminder > 0 {
                            Label("提前 \(reminderText(reminder))", systemImage: "bell")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(asString(event["title"]).isEmpty ? "未命名日程" : asString(event["title"]))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if !place.isEmpty {
                        Label(place, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func reminderText(_ minutes: Int) -> String {
        if minutes >= 1440 && minutes % 1440 == 0 { return "\(minutes / 1440) 天" }
        if minutes >= 60 && minutes % 60 == 0 { return "\(minutes / 60) 小时" }
        return "\(minutes) 分钟"
    }

    // MARK: - Natural language input

    private var quickAddCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "用一句话添加",
                           subtitle: "本地规则先解析成草稿，确认后才会保存",
                           icon: "text.badge.plus")
            HStack(spacing: 10) {
                TextField("例如：下周三下午三点在图书馆开会，提前 30 分钟提醒", text: $parseText)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Palette.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .submitLabel(.done)
                    .onSubmit { Task { await parseNatural() } }
                Button {
                    Task { await parseNatural() }
                } label: {
                    if parsing {
                        ProgressView()
                            .frame(width: 82)
                    } else {
                        Label("解析", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .disabled(parsing || trimmed(parseText).isEmpty)
            }
            if !parseWarnings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(parseWarnings.enumerated()), id: \.offset) { item in
                        Label(item.element, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(Palette.warm)
                    }
                }
            }
        }
        .card(padding: 20)
    }

    // MARK: - Reminders & official calendar

    private var alertsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "需要留意的提醒",
                           subtitle: "按工作台设定的提前量触发",
                           icon: "bell.badge.fill")
            VStack(spacing: 9) {
                ForEach(Array(alerts.enumerated()), id: \.offset) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "bell.fill")
                            .foregroundStyle(Palette.warm)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(asString(item.element["title"]))
                                .font(.subheadline.weight(.semibold))
                            Text(CampusDate.eventTimeText(item.element))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Button("知道了") {
                            Task { await dismiss(item.element) }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                    .padding(11)
                    .background(Palette.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .card(padding: 20)
    }

    private func dismiss(_ event: JSON) async {
        do {
            _ = try await model.call("planner_dismiss", [
                "id": asString(event["id"]),
                "expected_revision": revision
            ])
            await load()
        } catch let apiError as APIError {
            error = apiError.message
        } catch let err {
            error = errorMessage(err)
        }
    }

    private var officialCalendarItems: [JSON] {
        officialItems.filter { !asDictArray($0["events"]).isEmpty }
    }

    private var officialCalendarCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                SectionHeading(title: "官方校历",
                               subtitle: asString(status["last_sync"]).isEmpty ? "尚未同步" : "上次同步：\(asString(status["last_sync"]))",
                               icon: "building.columns.fill")
                Spacer(minLength: 8)
                Button {
                    Task { await syncOfficial() }
                } label: {
                    if syncing {
                        ProgressView()
                    } else {
                        Label("同步官方校历", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(syncing || exporting)
            }
            let syncError = asString(status["error"])
            if !syncError.isEmpty {
                Label(syncError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Palette.warm)
            }
            if officialCalendarItems.isEmpty {
                EmptyStateView(icon: "building.columns",
                               title: "还没有官方校历日程",
                               message: "点“同步官方校历”从学校教务信息中整理日程。")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(officialCalendarItems.prefix(4).enumerated()), id: \.offset) { item in
                    let source = item.element
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(asDictArray(source["events"]).enumerated()), id: \.offset) { row in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(Palette.accent.opacity(0.7))
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 6)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asString(row.element["title"]).isEmpty ? "校历安排" : asString(row.element["title"]))
                                            .font(.subheadline.weight(.medium))
                                        Text(CampusDate.eventTimeText(row.element))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(officialTitle(source))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            Text("\(asDictArray(source["events"]).count) 条校历安排")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Palette.accent)
                    if item.offset < min(officialCalendarItems.count, 4) - 1 { Divider() }
                }
            }
        }
        .card(padding: 20)
    }

    private func officialTitle(_ source: JSON) -> String {
        let name = asString(source["name"])
        if !name.isEmpty { return name }
        let title = asString(source["title"])
        return title.isEmpty ? "官方信息" : title
    }
}

/// Add/edit sheet. It keeps the server revision it was opened with and lets the server
/// re-check that revision before saving, so concurrent edits are never silently overwritten.
private struct EventEditorSheet: View {
    @EnvironmentObject private var model: SessionModel
    @Environment(\.dismiss) private var dismiss

    let event: JSON
    let revision: Int
    let onChanged: () async -> Void

    @State private var title: String
    @State private var isAllDay: Bool
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var location: String
    @State private var notes: String
    @State private var reminder: Int
    @State private var saving = false
    @State private var deleting = false
    @State private var showDeleteConfirm = false
    @State private var errorText = ""
    @State private var showError = false

    private let existingID: String

    private struct ReminderChoice: Identifiable {
        let minutes: Int
        let label: String
        var id: Int { minutes }
    }

    private static let reminderChoices: [ReminderChoice] = [
        ReminderChoice(minutes: 0, label: "不提醒"),
        ReminderChoice(minutes: 10, label: "提前 10 分钟"),
        ReminderChoice(minutes: 30, label: "提前 30 分钟"),
        ReminderChoice(minutes: 60, label: "提前 1 小时"),
        ReminderChoice(minutes: 180, label: "提前 3 小时"),
        ReminderChoice(minutes: 1440, label: "提前 1 天")
    ]

    init(event: JSON, revision: Int, onChanged: @escaping () async -> Void) {
        self.event = event
        self.revision = revision
        self.onChanged = onChanged
        let id = asString(event["id"])
        self.existingID = id
        let allDay = asBool(event["all_day"])
        let rawStart = asString(event["start"])
        let rawEnd = asString(event["end"])
        let start = EventEditorSheet.parseStart(rawStart, allDay: allDay)
        let end = EventEditorSheet.parseEnd(rawEnd, allDay: allDay, start: start)
        _title = State(initialValue: asString(event["title"]))
        _isAllDay = State(initialValue: allDay)
        _startDate = State(initialValue: start)
        _endDate = State(initialValue: end)
        _location = State(initialValue: asString(event["location"]))
        _notes = State(initialValue: asString(event["notes"]))
        let rawReminder = event["reminder_minutes"] == nil ? 30 : asInt(event["reminder_minutes"])
        let fallback = EventEditorSheet.reminderChoices.contains(where: { $0.minutes == rawReminder }) ? rawReminder : 30
        _reminder = State(initialValue: fallback)
    }

    private static func parseStart(_ raw: String, allDay: Bool) -> Date {
        if allDay {
            if let parsed = CampusDate.parse(raw) { return parsed }
            return CampusDate.parse(CampusDate.dayKey()) ?? Date()
        }
        if let parsed = CampusDate.parse(raw) { return parsed }
        if let parsed = CampusDate.parse(raw + "T09:00:00+08:00") { return parsed }
        return Date()
    }

    private static func parseEnd(_ raw: String, allDay: Bool, start: Date) -> Date {
        if let parsed = CampusDate.parse(raw), parsed > start { return parsed }
        if allDay {
            return CampusDate.calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        }
        return start.addingTimeInterval(3600)
    }

    private var hasExisting: Bool { !existingID.isEmpty }

    private var invalidReason: String? {
        if trimmed(title).isEmpty { return "请输入日程标题。" }
        if trimmed(title).count > 200 { return "标题不能超过 200 个字符。" }
        if trimmed(location).count > 200 { return "地点不能超过 200 个字符。" }
        if trimmed(notes).count > 2000 { return "备注不能超过 2000 个字符。" }
        if isAllDay {
            if CampusDate.dayKey(endDate) <= CampusDate.dayKey(startDate) { return "结束日期必须晚于开始日期（结束日期不含当天）。" }
        } else if endDate <= startDate {
            return "结束时间必须晚于开始时间。"
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("日程内容") {
                    TextField("标题（必填）", text: $title)
                    Toggle("全天日程", isOn: $isAllDay)
                        .onChange(of: isAllDay) { _ in adjustDatesForMode() }
                }
                Section("时间") {
                    DatePicker("开始", selection: $startDate, displayedComponents: isAllDay ? .date : [.date, .hourAndMinute])
                    DatePicker(isAllDay ? "结束日期（不含）" : "结束", selection: $endDate, displayedComponents: isAllDay ? .date : [.date, .hourAndMinute])
                    if let invalidReason {
                        Label(invalidReason, systemImage: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(Palette.warm)
                    }
                }
                Section("提醒与地点") {
                    Picker("提前提醒", selection: $reminder) {
                        ForEach(EventEditorSheet.reminderChoices) { choice in
                            Text(choice.label).tag(choice.minutes)
                        }
                    }
                    TextField("地点（可选）", text: $location)
                    TextEditor(text: $notes)
                        .frame(minHeight: 84)
                        .overlay(alignment: .topLeading) {
                            if notes.isEmpty {
                                Text("备注（可选）")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                if hasExisting {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            if deleting {
                                ProgressView()
                            } else {
                                Label("删除此日程", systemImage: "trash")
                            }
                        }
                        .disabled(saving || deleting)
                    }
                }
            }
            .environment(\.timeZone, CampusDate.timeZone)
            .environment(\.calendar, CampusDate.calendar)
            .navigationTitle(hasExisting ? "编辑日程" : "新建日程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(saving || deleting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await save() } }
                        .disabled(saving || deleting || invalidReason != nil)
                }
            }
            .interactiveDismissDisabled(saving || deleting)
            .confirmationDialog("删除这个日程？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) { Task { await delete() } }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后无法恢复。")
            }
            .alert("无法完成", isPresented: $showError) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorText)
            }
        }
    }

    private func adjustDatesForMode() {
        if isAllDay {
            startDate = CampusDate.parse(CampusDate.dayKey(startDate)) ?? startDate
            let startKey = CampusDate.dayKey(startDate)
            let endKey = CampusDate.dayKey(endDate)
            if endKey <= startKey {
                endDate = CampusDate.calendar.date(byAdding: .day, value: 1, to: startDate) ?? startDate.addingTimeInterval(86400)
            }
        } else {
            let start = startDate
            if endDate <= start { endDate = start.addingTimeInterval(3600) }
        }
    }

    private func save() async {
        guard invalidReason == nil, !saving else { return }
        saving = true
        defer { saving = false }
        var payload: JSON = [
            "title": trimmed(title),
            "all_day": isAllDay,
            "start": isAllDay ? CampusDate.dayKey(startDate) : CampusDate.timeKey(startDate),
            "end": isAllDay ? CampusDate.dayKey(endDate) : CampusDate.timeKey(endDate),
            "reminder_minutes": reminder,
            "location": trimmed(location),
            "notes": trimmed(notes)
        ]
        if hasExisting { payload["id"] = existingID }
        do {
            _ = try await model.call("planner_save", ["event": payload, "expected_revision": revision])
            await onChanged()
            dismiss()
        } catch let apiError as APIError {
            errorText = apiError.message
            showError = true
        } catch {
            errorText = errorMessage(error)
            showError = true
        }
    }

    private func delete() async {
        guard hasExisting, !deleting else { return }
        deleting = true
        defer { deleting = false }
        do {
            _ = try await model.call("planner_delete", ["id": existingID, "expected_revision": revision])
            await onChanged()
            dismiss()
        } catch let apiError as APIError {
            errorText = apiError.message
            showError = true
        } catch {
            errorText = errorMessage(error)
            showError = true
        }
    }
}
