import PMCore
import SwiftUI

// MARK: Formatting

@MainActor
enum Fmt {
    static let zh = Locale(identifier: "zh_CN")

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = zh
        f.dateFormat = "M月d日 EEE"
        return f
    }()

    private static let fullDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = zh
        f.dateFormat = "yyyy年M月d日 EEE"
        return f
    }()

    /// 今天 / 明天 / 昨天 / 12月5日 周六 (year added when not the current year).
    static func day(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "今天" }
        if cal.isDateInTomorrow(date) { return "明天" }
        if cal.isDateInYesterday(date) { return "昨天" }
        if cal.component(.year, from: date) != cal.component(.year, from: .now) {
            return fullDayFormatter.string(from: date)
        }
        return dayFormatter.string(from: date)
    }

    /// Compact "12月5日" (no weekday), for tight layouts.
    static func short(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: zh).month(.defaultDigits).day())
    }

    static func weekdayHeader(_ date: Date) -> String { dayFormatter.string(from: date) }

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }

    static func dayTime(_ date: Date) -> String { "\(day(date)) \(time(date))" }

    /// Shows the time only when it is not midnight.
    static func dayMaybeTime(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return comps.hour == 0 && comps.minute == 0 ? day(date) : dayTime(date)
    }

    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}

// MARK: Colors

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0x4F7DF3
        self.init(
            red: Double((v >> 16) & 0xFF) / 255,
            green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255
        )
    }
}

enum ProjectStyle {
    static let colors = ["#4F7DF3", "#22A06B", "#F59E0B", "#E5484D", "#8E4EC6", "#0EA5E9", "#EC4899", "#64748B"]
    static let icons = ["folder", "checklist", "globe", "hammer", "paintbrush", "chart.bar", "book",
                        "briefcase", "lightbulb", "person.2", "cart", "heart", "graduationcap", "airplane"]
}

// MARK: Small views

struct ProjectTag: View {
    let project: Project

    var body: some View {
        Label(project.name, systemImage: project.icon)
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(Color(hex: project.colorHex))
            .lineLimit(1)
    }
}

struct ProjectIcon: View {
    let project: Project
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: project.icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: project.colorHex), in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}

struct ProgressLine: View {
    let value: Double
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: value).tint(tint)
            Text(Fmt.percent(value))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36, alignment: .trailing)
        }
    }
}

struct EmptyRow: View {
    let text: String
    var body: some View { Text(text).foregroundStyle(.secondary) }
}

/// Toggle + DatePicker for an optional date.
struct OptionalDateRow: View {
    let title: String
    @Binding var date: Date?
    var includesTime = false

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { date != nil },
            set: { date = $0 ? (date ?? Calendar.current.startOfDay(for: .now)) : nil }
        ))
        if let current = date {
            DatePicker(
                title,
                selection: Binding(get: { current }, set: { date = $0 }),
                displayedComponents: includesTime ? [.date, .hourAndMinute] : [.date]
            )
        }
    }
}

extension View {
    /// Sensible sheet size on Mac; no-op on iPhone.
    func macSheetFrame(width: CGFloat = 460, height: CGFloat = 560) -> some View {
        #if os(macOS)
        frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
        #else
        self
        #endif
    }
}
