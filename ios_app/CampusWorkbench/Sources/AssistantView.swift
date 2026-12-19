import SwiftUI

/// Native chat over the workbench's `workbench_ask` operation. The conversation is kept in
/// memory on this iPad; answers and their cited sources come from the paired computer service.
struct AssistantView: View {
    @EnvironmentObject private var model: SessionModel

    @State private var messages: [ChatMessage] = []
    @State private var input = ""
    @State private var sending = false

    private static let suggestions = [
        "总结一下今天的校园通知",
        "帮我规划本周的学习安排",
        "校内保研政策有哪些要点？",
        "根据我的简历草稿给修改建议"
    ]

    private let bottomAnchor = "assistant-bottom-anchor"

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if messages.isEmpty {
                            welcome
                        } else {
                            ForEach(messages) { message in
                                bubble(message)
                            }
                        }
                        if sending { typingIndicator }
                        Color.clear.frame(height: 1).id(bottomAnchor)
                    }
                    .frame(maxWidth: 900, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 20)
                }
                .onChange(of: messages.count) { _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: sending) { _ in
                    scrollToBottom(proxy)
                }
            }
            composer
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("AI 助手")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    messages = []
                } label: {
                    Label("清空对话", systemImage: "trash")
                }
                .disabled(messages.isEmpty || sending)
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(bottomAnchor, anchor: .bottom)
            }
        }
    }

    // MARK: - Welcome

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Palette.accent.opacity(0.12))
                        .frame(width: 56, height: 56)
                    Image(systemName: "sparkles")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("有什么可以帮你？")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("基于电脑工作台里的校园资料、校历与个人档案")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Text("直接输入问题。回答会列出参考来源；如果本次 AI 调用可能产生费用，会先弹窗确认，取消则不会发出请求。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                Text("可以这样问")
                    .font(.subheadline.weight(.semibold))
                ForEach(Array(Self.suggestions.enumerated()), id: \.offset) { item in
                    Button {
                        Task { await send(item.element) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "text.bubble")
                                .foregroundStyle(Palette.accent)
                            Text(item.element)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 6)
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Palette.accent.opacity(0.10), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(sending)
                }
            }
        }
        .padding(.top, 10)
    }

    // MARK: - Messages

    private struct ChatMessage: Identifiable {
        let id = UUID()
        let isUser: Bool
        let text: String
        let sources: [ChatSource]
        let isError: Bool
    }

    private struct ChatSource: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let url: URL?
    }

    private func bubble(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if message.isUser { Spacer(minLength: 56) }
            if !message.isUser {
                ZStack {
                    Circle()
                        .fill(Palette.accentSoft)
                        .frame(width: 32, height: 32)
                    Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(message.isError ? Palette.warm : Palette.accent)
                }
                .padding(.trailing, 10)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(message.text)
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(message.isUser ? Color.white : Color.primary)
                if !message.sources.isEmpty {
                    Divider().overlay(message.isUser ? Color.white.opacity(0.25) : Color.secondary.opacity(0.25))
                    DisclosureGroup("参考来源（\(message.sources.count)）") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(message.sources) { source in
                                sourceRow(source)
                            }
                        }
                        .padding(.top, 8)
                    }
                    .font(.caption.weight(.semibold))
                    .tint(Palette.accent)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(
                message.isUser ? Palette.accent : (message.isError ? Palette.warm.opacity(0.10) : Palette.card),
                in: RoundedRectangle(cornerRadius: 17, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .stroke(message.isUser ? Color.clear : (message.isError ? Palette.warm.opacity(0.35) : Palette.accent.opacity(0.09)), lineWidth: 1)
            )
            if !message.isUser { Spacer(minLength: 28) }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
    }

    @ViewBuilder
    private func sourceRow(_ source: ChatSource) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let url = source.url {
                Link(destination: url) {
                    HStack(spacing: 5) {
                        Text(source.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.accent)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "arrow.up.right.square")
                            .font(.caption2)
                            .foregroundStyle(Palette.accent)
                    }
                }
            } else {
                Text(source.title)
                    .font(.caption.weight(.semibold))
            }
            if !source.detail.isEmpty {
                Text(source.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var typingIndicator: some View {
        HStack(spacing: 9) {
            ProgressView()
                .scaleEffect(0.8)
            Text("正在思考…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .padding(.leading, 42)
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("输入问题，例如：帮我总结本周需要关注的通知", text: $input, axis: .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Palette.field, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .submitLabel(.send)
                        .onSubmit { Task { await send() } }
                        .disabled(sending)
                    Button {
                        Task { await send() }
                    } label: {
                        if sending {
                            ProgressView()
                                .frame(width: 40, height: 40)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(trimmed(input).isEmpty ? Color.secondary.opacity(0.45) : Palette.accent)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(sending || trimmed(input).isEmpty)
                    .accessibilityLabel("发送")
                }
                Text("回答由你的模型配置生成；确认费用后才发送 AI 请求。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .background(.bar)
        }
    }

    // MARK: - Send

    private func send(_ preset: String? = nil) async {
        let question = trimmed(preset ?? input)
        guard !question.isEmpty, !sending else { return }
        if preset == nil { input = "" }
        messages.append(ChatMessage(isUser: true, text: question, sources: [], isError: false))
        sending = true
        defer { sending = false }
        do {
            let value = try await model.call("workbench_ask", ["q": question], timeout: 300)
            let object = asJSON(value)
            let text = asString(object["text"])
            let sources = parseSources(object["sources"])
            if text.isEmpty {
                messages.append(ChatMessage(isUser: false, text: "助手没有返回文字内容，请稍后重试。", sources: sources, isError: true))
            } else {
                messages.append(ChatMessage(isUser: false, text: text, sources: sources, isError: false))
            }
        } catch let apiError as APIError {
            messages.append(ChatMessage(isUser: false, text: apiError.message, sources: [], isError: true))
        } catch {
            messages.append(ChatMessage(isUser: false, text: errorMessage(error), sources: [], isError: true))
        }
    }

    private func parseSources(_ value: Any?) -> [ChatSource] {
        asDictArray(value).compactMap { item in
            let title = firstText(item, keys: ["title", "name", "author", "source"])
            let detail = firstText(item, keys: ["text", "summary", "source", "time"])
            let url = safeURL(asString(item["url"]))
            if title.isEmpty && detail.isEmpty { return nil }
            return ChatSource(title: title.isEmpty ? "参考资料" : title, detail: detail, url: url)
        }
    }

    private func firstText(_ item: JSON, keys: [String]) -> String {
        for key in keys {
            let text = asString(item[key])
            if !text.isEmpty { return text }
        }
        return ""
    }
}
