import SwiftUI

/// Native personal archive: profile, credit assessment preview, evidence records and
/// academic data. All edits go through the encrypted workbench API, never through a web view.
struct PersonalView: View {
    @EnvironmentObject private var model: SessionModel

    @State private var scope = "recommendation"
    @State private var overview: JSON = [:]
    @State private var loading = true
    @State private var error: String?
    @State private var activeSheet: SheetItem?

    private struct SheetItem: Identifiable {
        enum Kind {
            case profile
            case academic
            case record(JSON)
        }
        let id = UUID()
        let kind: Kind
    }

    private static let recordCategories = ["竞赛", "奖项", "证书", "志愿", "科研", "实习", "学生工作", "奖惩", "其他"]

    private var revision: Int { asInt(overview["revision"]) }
    private var profile: JSON { asJSON(overview["profile"]) }
    private var academic: JSON { asJSON(overview["academic"]) }
    private var records: [JSON] { asDictArray(overview["records"]) }
    private var policy: JSON { asJSON(overview["policy"]) }
    private var score: JSON { asJSON(overview["score"]) }

    private var scopeTitle: String {
        scope == "recommendation" ? "推免测算" : "综合测评"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if loading && overview.isEmpty {
                    LoadingStateView(text: "正在读取个人档案…")
                        .frame(maxWidth: .infinity, minHeight: 420)
                } else if let error, overview.isEmpty {
                    ErrorBanner(message: error) { Task { await load(showLoading: true) } }
                        .padding(.top, 30)
                } else {
                    if let error {
                        ErrorBanner(message: error) { Task { await load(showLoading: true) } }
                    }
                    scopeBar
                    profileCard
                    scoreCard
                    policyCard
                    recordsCard
                    academicCard
                }
            }
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 10)
            .padding(.bottom, 44)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("个人档案")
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
        .onChange(of: scope) { _ in
            Task { await load(showLoading: true) }
        }
        .sheet(item: $activeSheet) { item in
            sheetContent(item).environmentObject(model)
        }
    }

    // MARK: - Data

    private func load(showLoading: Bool = false) async {
        if showLoading { loading = true }
        do {
            let value = try await model.call("personal_overview", ["scope": scope])
            overview = asJSON(value)
            error = nil
        } catch let apiError as APIError {
            error = apiError.message
        } catch {
            error = errorMessage(error)
        }
        loading = false
    }

    @ViewBuilder
    private func sheetContent(_ item: SheetItem) -> some View {
        switch item.kind {
        case .profile:
            ProfileEditorSheet(profile: profile, revision: revision) {
                await load()
            }
        case .academic:
            AcademicEditorSheet(academic: academic, revision: revision) {
                await load()
            }
        case .record(let record):
            RecordEditorSheet(record: record, categories: Self.recordCategories, revision: revision) {
                await load()
            }
        }
    }

    // MARK: - Scope & profile

    private var scopeBar: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("测算口径")
                    .font(.subheadline.weight(.semibold))
                Text("两种口径分别保存规则，测算结果仅供参考。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Picker("测算口径", selection: $scope) {
                Text("推免测算").tag("recommendation")
                Text("综合测评").tag("assessment")
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 300)
        }
        .padding(.horizontal, 4)
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Palette.accentSoft)
                        .frame(width: 68, height: 68)
                    Text(profileInitial)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.accent)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(asString(profile["name"]).isEmpty ? "未填写姓名" : asString(profile["name"]))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text(profileSummary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                Button {
                    activeSheet = SheetItem(kind: .profile)
                } label: {
                    Label("编辑档案", systemImage: "square.and.pencil")
                }
                .buttonStyle(.bordered)
                .tint(Palette.accent)
            }
            if !asString(profile["intro"]).isEmpty {
                Text(asString(profile["intro"]))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 420), spacing: 12)], alignment: .leading, spacing: 10) {
                InfoRow(label: "学号", value: textOrDash(asString(profile["student_id"])))
                InfoRow(label: "学院", value: textOrDash(asString(profile["college"])))
                InfoRow(label: "专业", value: textOrDash(asString(profile["major"])))
                InfoRow(label: "邮箱", value: textOrDash(asString(profile["email"])))
                InfoRow(label: "电话", value: textOrDash(asString(profile["phone"])))
                InfoRow(label: "年级", value: textOrDash(asString(profile["cohort"])))
            }
        }
        .card(padding: 20)
    }

    private var profileInitial: String {
        let name = asString(profile["name"])
        return name.isEmpty ? "我" : String(name.prefix(1))
    }

    private var profileSummary: String {
        let parts = ["school", "college", "major", "cohort"]
            .map { asString(profile[$0]) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? "完善个人信息，让简历和测算更准确" : parts.joined(separator: " · ")
    }

    // MARK: - Score

    private var scoreCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeading(title: scoreTitle,
                           subtitle: policyConfirmed ? "依据已确认的规则估算" : "规则尚未确认，以下数值仅为草稿估算",
                           icon: "function")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 146, maximum: 260), spacing: 12)], spacing: 12) {
                ScoreMetric(title: "估算总分", value: numberText(score["total"], digits: 2), caption: scopeTitle, tint: Palette.accent)
                ScoreMetric(title: "G1 学业成绩", value: numberText(score["g1"], digits: 3), caption: "按规则折算", tint: Color(red: 0.20, green: 0.40, blue: 0.68))
                ScoreMetric(title: "G2 综合表现", value: numberText(score["g2"], digits: 3), caption: scoreG2Caption, tint: Palette.warm)
                ScoreMetric(title: "G3 发展素质", value: numberText(score["g3"], digits: 3), caption: "按规则封顶", tint: Color(red: 0.46, green: 0.33, blue: 0.64))
                ScoreMetric(title: "课程加权绩点", value: numberText(score["gpa"], digits: 3), caption: asBool(score["gpa_complete"]) ? "已录入课程计算" : "课程数据尚不完整", tint: Color(red: 0.14, green: 0.48, blue: 0.48))
            }
            if !policyConfirmed {
                Label("请先在电脑工作台核对并确认《\(scopeTitle)》规则；确认前不应把此结果当作最终结论。", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.warm)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let pending = asArray(score["pending"]).compactMap { $0 as? String }
            if !pending.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(pending.enumerated()), id: \.offset) { item in
                        Label(item.element, systemImage: "circle.dashed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            let disclaimer = asString(score["label"])
            if !disclaimer.isEmpty {
                Text(disclaimer)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .card(padding: 20)
    }

    private var scoreTitle: String {
        scopeTitle + "结果"
    }

    private var policyConfirmed: Bool {
        asBool(policy["confirmed"]) && asBool(score["confirmed_policy"])
    }

    private var scoreG2Caption: String {
        let term = asString(score["g2_term"])
        let mode = asString(policy["g2_mode"])
        var parts: [String] = []
        if mode == "gpa10" { parts.append("按绩点换算") }
        if !term.isEmpty { parts.append(term) }
        return parts.isEmpty ? "按规则折算" : parts.joined(separator: " · ")
    }

    // MARK: - Policy

    private var policyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                SectionHeading(title: "\(scopeTitle)规则",
                               subtitle: asString(policy["title"]).isEmpty ? "尚未设置规则" : asString(policy["title"]),
                               icon: "checkmark.seal.fill")
                Spacer(minLength: 8)
                Pill(text: policyConfirmed ? "已确认" : "待确认", color: policyConfirmed ? Palette.accent : Palette.warm)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 420), spacing: 12)], alignment: .leading, spacing: 10) {
                InfoRow(label: "规则版本", value: textOrDash(asString(policy["version"])))
                InfoRow(label: "适用学年", value: textOrDash(asString(policy["applicable_year"])))
                InfoRow(label: "G1 权重", value: percentText(policy["g1"]))
                InfoRow(label: "G3 上限", value: percentText(policy["g3_cap"]))
            }
            if let url = safeURL(asString(policy["source"])) {
                Link(destination: url) {
                    Label("打开学校官方政策来源", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.semibold))
                }
            } else {
                Text("规则来源和分值权重请在电脑工作台的“个人档案 → 政策规则”中核对后确认。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .card(padding: 20)
    }

    private func percentText(_ value: Any?) -> String {
        guard let number = asNumber(value) else { return "—" }
        return numberText(number, digits: 3) + "%"
    }

    // MARK: - Records

    private var recordsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                SectionHeading(title: "个人材料",
                               subtitle: records.isEmpty ? "暂无材料" : "共 \(records.count) 项 · 点击可编辑",
                               icon: "doc.on.doc.fill")
                Spacer(minLength: 8)
                Button {
                    activeSheet = SheetItem(kind: .record([:]))
                } label: {
                    Label("添加材料", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(Palette.accent)
            }
            if records.isEmpty {
                EmptyStateView(icon: "doc.badge.plus",
                               title: "还没有个人材料",
                               message: "添加竞赛、科研、实习、证书等已确认的材料，简历和测算会自动更新。")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(records.enumerated()), id: \.offset) { item in
                        recordRow(item.element)
                    }
                }
            }
        }
        .card(padding: 20)
    }

    private func recordRow(_ record: JSON) -> some View {
        let category = asString(record["category"]).isEmpty ? "其他" : asString(record["category"])
        let color = categoryColor(category)
        let detailParts = [asString(record["date"]), asString(record["issuer"]), asString(record["level"])].filter { !$0.isEmpty }
        let hasFile = !asJSON(record["file"]).isEmpty
        return Button {
            activeSheet = SheetItem(kind: .record(record))
        } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(color.opacity(0.13))
                        .frame(width: 38, height: 38)
                    Image(systemName: categoryIcon(category))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(color)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(asString(record["title"]))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if !detailParts.isEmpty {
                        Text(detailParts.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 8) {
                        Pill(text: category, color: color)
                        if asBool(record["confirmed"]) {
                            Pill(text: "已核对", color: Palette.accent)
                        } else {
                            Pill(text: "待核对", color: Palette.warm)
                        }
                        if hasFile {
                            Label("有附件", systemImage: "paperclip")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 5)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func categoryColor(_ category: String) -> Color {
        switch category {
        case "竞赛": return Color(red: 0.72, green: 0.38, blue: 0.16)
        case "科研": return Color(red: 0.20, green: 0.40, blue: 0.68)
        case "奖项": return Color(red: 0.72, green: 0.50, blue: 0.12)
        case "志愿": return Color(red: 0.14, green: 0.48, blue: 0.48)
        case "实习": return Color(red: 0.46, green: 0.33, blue: 0.64)
        case "证书": return Color(red: 0.13, green: 0.36, blue: 0.62)
        case "学生工作": return Color(red: 0.62, green: 0.32, blue: 0.56)
        case "奖惩": return Color(red: 0.68, green: 0.24, blue: 0.24)
        default: return Color.secondary
        }
    }

    private func categoryIcon(_ category: String) -> String {
        switch category {
        case "竞赛": return "trophy.fill"
        case "科研": return "atom"
        case "奖项": return "medal.fill"
        case "志愿": return "heart.fill"
        case "实习": return "briefcase.fill"
        case "证书": return "checkmark.seal.fill"
        case "学生工作": return "person.2.fill"
        case "奖惩": return "exclamationmark.shield.fill"
        default: return "doc.text.fill"
        }
    }

    // MARK: - Academic

    private var academicCard: some View {
        let courses = asDictArray(academic["courses"])
        let timetable = asDictArray(academic["timetable"])
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                SectionHeading(title: "学业数据",
                               subtitle: "课程与课表用于绩点、简历和日程参考",
                               icon: "graduationcap.fill")
                Spacer(minLength: 8)
                Button {
                    activeSheet = SheetItem(kind: .academic)
                } label: {
                    Label("编辑学业数据", systemImage: "square.and.pencil")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(Palette.accent)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 12)], spacing: 12) {
                ScoreMetric(title: "已录入课程", value: "\(courses.count)", caption: "门", tint: Palette.accent)
                ScoreMetric(title: "应修学分", value: numberText(academic["required_credits"], digits: 1), caption: "毕业要求", tint: Color(red: 0.20, green: 0.40, blue: 0.68))
                ScoreMetric(title: "已获学分", value: numberText(academic["earned_credits"], digits: 1), caption: "已认定", tint: Color(red: 0.46, green: 0.33, blue: 0.64))
            }
            if !asString(academic["notes"]).isEmpty {
                Text(asString(academic["notes"]))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if courses.isEmpty && timetable.isEmpty {
                EmptyStateView(icon: "books.vertical",
                               title: "还没有录入课程",
                               message: "点“编辑学业数据”添加课程、学分和备注。")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            } else {
                if !courses.isEmpty {
                    DisclosureGroup("查看 \(courses.count) 门课程") {
                        VStack(spacing: 0) {
                            ForEach(Array(courses.enumerated()), id: \.offset) { item in
                                let course = item.element
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asString(course["name"]).isEmpty ? "未命名课程" : asString(course["name"]))
                                            .font(.subheadline.weight(.medium))
                                        Text([asString(course["term"]), "\(numberText(course["credits"], digits: 1)) 学分"].filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 6)
                                    Text(gradeText(course))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Palette.accent)
                                }
                                .padding(.vertical, 9)
                                if item.offset < courses.count - 1 { Divider() }
                            }
                        }
                    }
                    .tint(Palette.accent)
                }
                if !timetable.isEmpty {
                    DisclosureGroup("查看 \(timetable.count) 条课表记录") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(timetable.enumerated()), id: \.offset) { item in
                                Label(timetableText(item.element), systemImage: "clock")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                    }
                    .tint(Palette.accent)
                }
            }
        }
        .card(padding: 20)
    }

    private func gradeText(_ course: JSON) -> String {
        var parts: [String] = []
        let grade = asString(course["grade"])
        if !grade.isEmpty { parts.append(grade) }
        if let point = asNumber(course["grade_point"]) { parts.append("绩点 " + numberText(point, digits: 3)) }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    private func timetableText(_ item: JSON) -> String {
        let name = asString(item["name"]).isEmpty ? "课程" : asString(item["name"])
        var weekday = asString(item["weekday"])
        if let number = asNumber(item["weekday"]), weekday.isEmpty { weekday = "周\(Int(number))" }
        let start = asString(item["start"]).isEmpty ? (asNumber(item["start"]).map { numberText($0) } ?? "") : asString(item["start"])
        let end = asString(item["end"]).isEmpty ? (asNumber(item["end"]).map { numberText($0) } ?? "") : asString(item["end"])
        let span = [weekday, start, end].filter { !$0.isEmpty }.joined(separator: " ")
        let place = asString(item["location"])
        return [name, span, place].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct ScoreMetric: View {
    let title: String
    let value: String
    let caption: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(Palette.field, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

// MARK: - Profile editor

private struct ProfileEditorSheet: View {
    @EnvironmentObject private var model: SessionModel
    @Environment(\.dismiss) private var dismiss

    let original: JSON
    let revision: Int
    let onChanged: () async -> Void

    @State private var name: String
    @State private var school: String
    @State private var college: String
    @State private var major: String
    @State private var cohort: String
    @State private var studentID: String
    @State private var email: String
    @State private var phone: String
    @State private var intro: String
    @State private var saving = false
    @State private var errorText = ""
    @State private var showError = false

    init(profile: JSON, revision: Int, onChanged: @escaping () async -> Void) {
        self.original = profile
        self.revision = revision
        self.onChanged = onChanged
        _name = State(initialValue: asString(profile["name"]))
        _school = State(initialValue: asString(profile["school"]))
        _college = State(initialValue: asString(profile["college"]))
        _major = State(initialValue: asString(profile["major"]))
        _cohort = State(initialValue: asString(profile["cohort"]))
        _studentID = State(initialValue: asString(profile["student_id"]))
        _email = State(initialValue: asString(profile["email"]))
        _phone = State(initialValue: asString(profile["phone"]))
        _intro = State(initialValue: asString(profile["intro"]))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("姓名", text: $name)
                    TextField("学校", text: $school)
                    TextField("学院", text: $college)
                    TextField("专业", text: $major)
                    TextField("年级（如 2026级）", text: $cohort)
                }
                Section("联系方式") {
                    TextField("学号", text: $studentID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("邮箱", text: $email)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                    TextField("电话", text: $phone)
                        .keyboardType(.phonePad)
                }
                Section("个人简介") {
                    TextEditor(text: $intro)
                        .frame(minHeight: 100)
                        .overlay(alignment: .topLeading) {
                            if intro.isEmpty {
                                Text("一句话介绍你的方向、兴趣或优势（可选）")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                Section {
                    Text("资料保存在电脑工作台；修改后，已生成的简历草稿会标记为待重新审核。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("编辑个人档案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await save() } }
                        .disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .alert("无法保存", isPresented: $showError) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorText)
            }
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        var payload = original
        payload["name"] = trimmed(name)
        payload["school"] = trimmed(school)
        payload["college"] = trimmed(college)
        payload["major"] = trimmed(major)
        payload["cohort"] = trimmed(cohort)
        payload["student_id"] = trimmed(studentID)
        payload["email"] = trimmed(email)
        payload["phone"] = trimmed(phone)
        payload["intro"] = trimmed(intro)
        do {
            _ = try await model.call("personal_save_profile", ["profile": payload, "expected_revision": revision])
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

// MARK: - Record editor

private struct RecordEditorSheet: View {
    @EnvironmentObject private var model: SessionModel
    @Environment(\.dismiss) private var dismiss

    let original: JSON
    let categories: [String]
    let revision: Int
    let onChanged: () async -> Void

    @State private var title: String
    @State private var category: String
    @State private var date: String
    @State private var level: String
    @State private var issuer: String
    @State private var description: String
    @State private var confirmed: Bool
    @State private var saving = false
    @State private var deleting = false
    @State private var showDeleteConfirm = false
    @State private var errorText = ""
    @State private var showError = false

    private let existingID: String

    init(record: JSON, categories: [String], revision: Int, onChanged: @escaping () async -> Void) {
        self.original = record
        self.categories = categories
        self.revision = revision
        self.onChanged = onChanged
        self.existingID = asString(record["id"])
        let value = asString(record["category"])
        _category = State(initialValue: categories.contains(value) ? value : (categories.last ?? "其他"))
        _title = State(initialValue: asString(record["title"]))
        _date = State(initialValue: asString(record["date"]))
        _level = State(initialValue: asString(record["level"]))
        _issuer = State(initialValue: asString(record["issuer"]))
        _description = State(initialValue: asString(record["description"]))
        _confirmed = State(initialValue: asBool(record["confirmed"]))
    }

    private var hasExisting: Bool { !existingID.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("材料信息") {
                    TextField("标题（必填）", text: $title)
                    Picker("分类", selection: $category) {
                        ForEach(categories, id: \.self) { text in
                            Text(text).tag(text)
                        }
                    }
                    TextField("时间（如 2026-05-20）", text: $date)
                    TextField("级别（如 国家级、校级）", text: $level)
                    TextField("颁发单位 / 组织方", text: $issuer)
                }
                Section("详细说明") {
                    TextEditor(text: $description)
                        .frame(minHeight: 110)
                        .overlay(alignment: .topLeading) {
                            if description.isEmpty {
                                Text("获奖等级、项目内容、你的职责或成果")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                Section {
                    Toggle("材料已核对，可用于简历和测算", isOn: $confirmed)
                } footer: {
                    Text("只有已核对的材料才会进入生成式简历；作为加分项目还需要在电脑工作台确认分值与条款。")
                }
                if hasExisting {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            if deleting {
                                ProgressView()
                            } else {
                                Label("删除这份材料", systemImage: "trash")
                            }
                        }
                        .disabled(saving || deleting)
                    }
                }
            }
            .navigationTitle(hasExisting ? "编辑材料" : "添加材料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(saving || deleting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await save() } }
                        .disabled(saving || deleting || trimmed(title).isEmpty)
                }
            }
            .interactiveDismissDisabled(saving || deleting)
            .confirmationDialog("删除这份材料？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) { Task { await delete() } }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后无法恢复；引用它的简历草稿会重新生成。")
            }
            .alert("无法完成", isPresented: $showError) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorText)
            }
        }
    }

    private func save() async {
        guard !saving, !trimmed(title).isEmpty else { return }
        saving = true
        defer { saving = false }
        var payload: JSON = [
            "title": trimmed(title),
            "category": category,
            "date": trimmed(date),
            "level": trimmed(level),
            "issuer": trimmed(issuer),
            "description": trimmed(description),
            "confirmed": confirmed,
            "expected_revision": revision
        ]
        if hasExisting { payload["id"] = existingID }
        do {
            _ = try await model.call("personal_save_record", payload)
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
            _ = try await model.call("personal_delete_record", ["id": existingID, "expected_revision": revision])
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

// MARK: - Academic editor

private struct CourseDraft: Identifiable {
    let id = UUID()
    var name: String
    var term: String
    var grade: String
    var credits: Double
    var gradePoint: Double
}

private struct AcademicEditorSheet: View {
    @EnvironmentObject private var model: SessionModel
    @Environment(\.dismiss) private var dismiss

    let original: JSON
    let revision: Int
    let onChanged: () async -> Void

    @State private var requiredCredits: Double
    @State private var earnedCredits: Double
    @State private var notes: String
    @State private var courses: [CourseDraft]
    @State private var saving = false
    @State private var errorText = ""
    @State private var showError = false

    init(academic: JSON, revision: Int, onChanged: @escaping () async -> Void) {
        self.original = academic
        self.revision = revision
        self.onChanged = onChanged
        _requiredCredits = State(initialValue: asDouble(academic["required_credits"]))
        _earnedCredits = State(initialValue: asDouble(academic["earned_credits"]))
        _notes = State(initialValue: asString(academic["notes"]))
        _courses = State(initialValue: asDictArray(academic["courses"]).map { course in
            CourseDraft(name: asString(course["name"]),
                        term: asString(course["term"]),
                        grade: asString(course["grade"]),
                        credits: asDouble(course["credits"]),
                        gradePoint: asDouble(course["grade_point"]))
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("学分概览") {
                    creditRow(title: "应修学分", value: $requiredCredits)
                    creditRow(title: "已获学分", value: $earnedCredits)
                }
                Section {
                    ForEach($courses) { $course in
                        HStack(alignment: .top, spacing: 8) {
                            courseRow(course: $course)
                            Button(role: .destructive) {
                                let id = course.wrappedValue.id
                                courses.removeAll { $0.id == id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("删除课程")
                        }
                    }
                    Button {
                        courses.append(CourseDraft(name: "", term: "", grade: "", credits: 0, gradePoint: 0))
                    } label: {
                        Label("添加一门课程", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("课程（\(courses.count)）")
                } footer: {
                    Text("点击右侧的删除按钮可移除课程。课程名称为空的记录不会被保存；成绩可填写为“85”或“良好”等现有表述。")
                }
                Section("备注") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 90)
                }
                Section {
                    Text("课表记录由电脑工作台导入，此处编辑不会修改已导入的课表。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("编辑学业数据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await save() } }
                        .disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .alert("无法保存", isPresented: $showError) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorText)
            }
        }
    }

    private func creditRow(title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            TextField("0", value: value, format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
            Text("分")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func courseRow(course: Binding<CourseDraft>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("课程名称", text: course.name)
                .font(.headline)
            HStack(spacing: 8) {
                TextField("学期", text: course.term)
                TextField("成绩", text: course.grade)
                    .frame(maxWidth: 76)
            }
            HStack(spacing: 8) {
                Text("学分")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("0", value: course.credits, format: .number)
                    .keyboardType(.decimalPad)
                    .frame(maxWidth: 66)
                Text("绩点")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("0", value: course.gradePoint, format: .number)
                    .keyboardType(.decimalPad)
                    .frame(maxWidth: 66)
            }
            .textFieldStyle(.roundedBorder)
        }
        .padding(.vertical, 4)
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        var payload = original
        payload["required_credits"] = requiredCredits
        payload["earned_credits"] = earnedCredits
        payload["notes"] = trimmed(notes)
        let cleaned: [JSON] = courses
            .filter { !trimmed($0.name).isEmpty }
            .map { course in
                [
                    "name": trimmed(course.name),
                    "term": trimmed(course.term),
                    "credits": course.credits,
                    "grade": trimmed(course.grade),
                    "grade_point": course.gradePoint
                ] as JSON
            }
        payload["courses"] = cleaned
        do {
            _ = try await model.call("personal_save_academic", ["academic": payload, "expected_revision": revision])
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
