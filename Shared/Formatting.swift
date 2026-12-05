import SwiftUI

// Shared by the app and the widget extension.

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

extension Fmt {
    /// "15:00 · 还有 25 分钟" / "进行中 · 还剩 20 分钟" / "明天 10:00".
    static func meetingWhen(start: Date, end: Date, now: Date = .now) -> String {
        if start <= now && now < end {
            return "进行中 · 还剩 \(minutes(end.timeIntervalSince(now)))"
        }
        let interval = start.timeIntervalSince(now)
        if interval > 0, interval < 3 * 3600 {
            return "\(time(start)) · \(minutes(interval))后"
        }
        return dayTime(start)
    }

    /// "25 分钟" / "1 小时 5 分钟".
    static func minutes(_ interval: TimeInterval) -> String {
        let total = max(1, Int((interval / 60).rounded(.up)))
        if total < 60 { return "\(total) 分钟" }
        let h = total / 60, m = total % 60
        return m == 0 ? "\(h) 小时" : "\(h) 小时 \(m) 分钟"
    }
}
