import SwiftUI
import UIKit

/// The server returns loosely-typed JSON. Keeping it as dictionaries avoids brittle Codable models
/// when optional fields and nested structures vary between operations.
typealias JSON = [String: Any]

func asJSON(_ value: Any?) -> JSON { value as? JSON ?? [:] }
func asArray(_ value: Any?) -> [Any] { value as? [Any] ?? [] }
func asDictArray(_ value: Any?) -> [JSON] { (value as? [Any])?.compactMap { $0 as? JSON } ?? [] }

func asString(_ value: Any?) -> String {
    guard let value else { return "" }
    if value is NSNull { return "" }
    if let text = value as? String { return text }
    if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
        let double = number.doubleValue
        if double == double.rounded(), abs(double) < 9_000_000_000_000_000 {
            return String(number.int64Value)
        }
        return String(format: "%.2f", double)
    }
    return String(describing: value)
}

func asNumber(_ value: Any?) -> Double? {
    guard let value, !(value is NSNull) else { return nil }
    if let number = value as? NSNumber { return number.doubleValue }
    if let text = value as? String { return Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return nil
}

func asDouble(_ value: Any?) -> Double { asNumber(value) ?? 0 }
func asInt(_ value: Any?) -> Int { Int(asNumber(value) ?? 0) }

func asBool(_ value: Any?) -> Bool {
    guard let value, !(value is NSNull) else { return false }
    if let flag = value as? Bool { return flag }
    if let number = value as? NSNumber { return number.boolValue }
    if let text = value as? String {
        return ["true", "1", "yes", "on"].contains(text.lowercased())
    }
    return false
}

func trimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
}

func numberText(_ value: Any?, digits: Int = 0) -> String {
    guard let number = asNumber(value) else { return "—" }
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = digits
    formatter.minimumFractionDigits = 0
    return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
}

func textOrDash(_ text: String) -> String { text.isEmpty ? "—" : text }

func safeURL(_ raw: String) -> URL? {
    let text = trimmed(raw)
    guard let url = URL(string: text),
          url.scheme?.lowercased() == "https", url.host != nil,
          url.user == nil, url.password == nil else { return nil }
    return url
}

/// A short Chinese error message for any thrown value.
func errorMessage(_ error: Error) -> String {
    if let api = error as? APIError { return api.message }
    return (error as NSError).localizedDescription
}

enum Palette {
    static let accent = Color(red: 0.07, green: 0.42, blue: 0.37)
    static let accentSoft = Color(red: 0.07, green: 0.42, blue: 0.37).opacity(0.12)
    static let warm = Color(red: 0.78, green: 0.48, blue: 0.12)
    static let background = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let field = Color(uiColor: .tertiarySystemGroupedBackground)
}

enum CampusDate {
    static let timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone.current

    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = timeZone
        value.locale = Locale(identifier: "zh_CN")
        value.firstWeekday = 2
        return value
    }

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy年M月"
        return formatter
    }()

    static func dayKey(_ date: Date = Date()) -> String { dayFormatter.string(from: date) }

    /// The server expects local Beijing time as `yyyy-MM-ddTHH:mm+08:00`.
    static func timeKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.string(from: date) + "+08:00"
    }

    static func parse(_ raw: String) -> Date? {
        let text = trimmed(raw)
        if text.isEmpty { return nil }
        if text.count <= 10 {
            return dayFormatter.date(from: String(text.prefix(10)))
        }
        let normalized = text.replacingOccurrences(of: " ", with: "T")
        for pattern in ["yyyy-MM-dd'T'HH:mmXXXXX", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = pattern
            if let date = formatter.date(from: normalized) { return date }
        }
        let iso = ISO8601DateFormatter()
        iso.timeZone = timeZone
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: text)
    }

    static func monthTitle(_ date: Date) -> String { monthFormatter.string(from: date) }

    static func monthDay(_ raw: String) -> String {
        let key = String(raw.prefix(10))
        guard let date = dayFormatter.date(from: key) else { return key }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }

    static func weekdayName(_ date: Date) -> String {
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let index = calendar.component(.weekday, from: date) - 1
        return names[max(0, min(6, index))]
    }

    static func prettyDay(_ key: String) -> String {
        guard let date = dayFormatter.date(from: String(key.prefix(10))) else { return key }
        return monthDay(key) + " " + weekdayName(date)
    }

    static func todayLabel() -> String { prettyDay(dayKey()) }

    static func hm(_ raw: String) -> String {
        let text = trimmed(raw)
        guard text.count >= 16 else { return text }
        let start = text.index(text.startIndex, offsetBy: 11)
        let end = text.index(start, offsetBy: 5)
        return String(text[start..<end])
    }

    static func eventTimeText(_ event: JSON) -> String {
        let startRaw = asString(event["start"])
        let endRaw = asString(event["end"])
        let allDay = asBool(event["all_day"])
        if startRaw.isEmpty { return "时间待定" }
        if allDay {
            let start = String(startRaw.prefix(10))
            let end = String(endRaw.prefix(10))
            if !end.isEmpty, let endDate = dayFormatter.date(from: end),
               let lastDate = calendar.date(byAdding: .day, value: -1, to: endDate) {
                let last = dayKey(lastDate)
                if last > start { return "\(monthDay(start)) – \(monthDay(last)) · 全天" }
            }
            return "\(monthDay(start)) · 全天"
        }
        let startDay = String(startRaw.prefix(10))
        if endRaw.isEmpty { return "\(monthDay(startDay)) \(hm(startRaw))" }
        let endDay = String(endRaw.prefix(10))
        if endDay == startDay { return "\(monthDay(startDay)) \(hm(startRaw))–\(hm(endRaw))" }
        return "\(monthDay(startDay)) \(hm(startRaw)) – \(monthDay(endDay)) \(hm(endRaw))"
    }

    static func eventOccursOn(_ event: JSON, day: String) -> Bool {
        let startRaw = asString(event["start"])
        guard !startRaw.isEmpty else { return false }
        let start = String(startRaw.prefix(10))
        let endRaw = asString(event["end"])
        let end = endRaw.isEmpty ? start : String(endRaw.prefix(10))
        if asBool(event["all_day"]) {
            return day >= start && day < (end > start ? end : nextDay(start))
        }
        return day >= start && day <= end
    }

    private static func nextDay(_ key: String) -> String {
        guard let date = dayFormatter.date(from: key),
              let next = calendar.date(byAdding: .day, value: 1, to: date) else { return key }
        return dayKey(next)
    }

    static func endAfterStart(_ event: JSON) -> String {
        let endRaw = asString(event["end"])
        if !endRaw.isEmpty { return endRaw }
        let startRaw = asString(event["start"])
        guard !startRaw.isEmpty else { return "" }
        if asBool(event["all_day"]) {
            return nextDay(String(startRaw.prefix(10)))
        }
        return startRaw
    }

    static func startOfMonth(_ date: Date) -> Date {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: parts) ?? date
    }

    static func addingMonths(_ date: Date, _ value: Int) -> Date {
        calendar.date(byAdding: .month, value: value, to: date) ?? date
    }

    /// Days of the month laid out in Monday-first weeks, padded with nil cells.
    static func monthGrid(_ month: Date) -> [Date?] {
        let parts = calendar.dateComponents([.year, .month], from: month)
        guard let first = calendar.date(from: parts),
              let range = calendar.range(of: .day, in: .month, for: first) else { return [] }
        let weekday = calendar.component(.weekday, from: first)
        let leading = (weekday + 5) % 7
        var result: [Date?] = Array(repeating: nil, count: leading)
        for offset in range {
            if let date = calendar.date(byAdding: .day, value: offset - 1, to: first) {
                result.append(date)
            }
        }
        while result.count % 7 != 0 { result.append(nil) }
        return result
    }
}

// MARK: - Shared UI building blocks

struct CardModifier: ViewModifier {
    var padding: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View { modifier(CardModifier(padding: padding)) }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String = ""
    var icon: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let icon {
                Image(systemName: icon).foregroundStyle(Palette.accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct Pill: View {
    let text: String
    var color: Color = Palette.accent

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.13), in: Capsule())
            .foregroundStyle(color)
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            if let retry {
                Button("重试", action: retry).font(.subheadline.weight(.semibold))
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String = ""

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Palette.accent.opacity(0.75))
            Text(title).font(.headline)
            if !message.isEmpty {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, 16)
    }
}

struct LoadingStateView: View {
    var text: String = "正在加载…"

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var caption: String = ""
    var icon: String = "chart.bar.fill"
    var tint: Color = Palette.accent

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                if !caption.isEmpty {
                    Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.05), lineWidth: 0.5)
        )
    }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(width: 86, alignment: .leading)
            Text(value).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
        }
    }
}

/// Presents the system share / save sheet for a temporary file created by the app.
struct ActivitySheet: UIViewControllerRepresentable {
    let item: SharedFile

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [item.url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
