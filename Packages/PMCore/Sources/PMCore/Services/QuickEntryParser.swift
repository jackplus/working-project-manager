import Foundation
import SwiftData

/// Result of parsing a one-line quick entry such as
/// `明天下午3点 和张三对齐需求 #Alpha !高`.
public struct QuickEntry: Equatable, Sendable {
    public enum Kind: Sendable, CaseIterable { case task, meeting, progressLog }

    public var kind: Kind
    public var title: String
    public var date: Date?
    /// Whether `date` carries an explicit time of day.
    public var hasTime: Bool
    public var projectName: String?
    public var priority: Priority?
    public var invalidDate: String? = nil
}

/// Lightweight rule-based parser.
///
/// Supported syntax:
/// - `#项目名` links a project, `!高` / `!中` / `!低` / `!!` sets priority
/// - day: 今天, 明天, 后天, 大后天, 今晚, 明晚, 周三, 本周五, 下周一, 12月25日, 12/25, 25号
/// - time: 下午3点, 3点半, 十点一刻, 15:30, 晚上8点 (with no period, 1–7 o'clock is read as PM)
/// - a leading `进展:` / `log:` makes a project progress log
/// - meeting keywords (会议, 沟通, 对齐, 评审, 复盘, sync, meeting…) make a meeting
public struct QuickEntryParser: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        var calendar = calendar
        calendar.firstWeekday = 2
        self.calendar = calendar
    }

    static let meetingKeywords = [
        "会议", "开会", "沟通", "对齐", "约谈", "面谈", "评审", "复盘", "周会", "例会", "站会", "碰头",
        "1on1", "1:1",
    ]
    static let logPrefixes = ["进展:", "进展：", "进展 ", "log:", "Log:"]

    public func parse(_ input: String, now: Date = Date()) -> QuickEntry {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var kind: QuickEntry.Kind = .task

        if let prefix = Self.logPrefixes.first(where: { text.hasPrefix($0) }) {
            kind = .progressLog
            text = String(text.dropFirst(prefix.count))
        }

        // #project
        var projectName: String?
        if let match = Self.firstMatch(#"[#＃]([^\s#＃!！]+)"#, in: text) {
            projectName = match.groups[0]
            text = match.removing(from: text)
        }

        // priority
        var priority: Priority?
        if let match = Self.firstMatch(#"[!！](高|中|低|high|medium|low)"#, in: text, options: [.caseInsensitive]) {
            switch match.groups[0]?.lowercased() {
            case "高", "high": priority = .high
            case "低", "low": priority = .low
            default: priority = .medium
            }
            text = match.removing(from: text)
        } else if let match = Self.firstMatch(#"(?<!\S)[!！]{2,3}(?!\S)"#, in: text) {
            priority = .high
            text = match.removing(from: text)
        }

        // day
        let startOfToday = calendar.startOfDay(for: now)
        var day: Date?
        var invalidDate: String?
        var impliedEvening = false
        if let result = parseDay(in: text, startOfToday: startOfToday) {
            day = result.date
            invalidDate = result.invalid
            impliedEvening = result.evening
            text = result.rest
        }

        // time
        var time: (hour: Int, minute: Int)?
        if let (parsedTime, rest) = parseTime(in: text, impliedEvening: impliedEvening, hasDay: day != nil) {
            time = parsedTime
            text = rest
        }

        var date: Date?
        var hasTime = false
        if invalidDate != nil {
            date = nil
        } else if day != nil || time != nil {
            let base = day ?? startOfToday
            if let time {
                date = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: base)
                hasTime = true
            } else {
                date = base
            }
        } else if let detected = Self.detectDate(in: text) {
            date = detected.date
            hasTime = true
            text = detected.rest
        }

        let title = text
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        if kind == .task, Self.looksLikeMeeting(title) {
            kind = .meeting
        }

        return QuickEntry(
            kind: kind,
            title: title,
            date: date,
            hasTime: hasTime,
            projectName: projectName,
            priority: priority,
            invalidDate: invalidDate
        )
    }

    private static func looksLikeMeeting(_ title: String) -> Bool {
        let taskPrefix = #"^(?:(?:请|先|帮我)\s*)?(整理|准备|撰写|写|记录|发送|发|查看|阅读|总结|更新|提交|修复|实现|取消|预约)"#
        if firstMatch(taskPrefix, in: title) != nil { return false }
        let englishTaskPrefix = #"^(prepare|write|review|send|summarize|fix|implement|cancel|schedule)\b"#
        if firstMatch(englishTaskPrefix, in: title, options: .caseInsensitive) != nil { return false }
        return meetingKeywords.contains(where: { title.contains($0) })
            || firstMatch(#"\b(meeting|sync|call)\b"#, in: title, options: .caseInsensitive) != nil
    }

    // MARK: Day

    private func parseDay(
        in text: String, startOfToday: Date
    ) -> (date: Date?, evening: Bool, rest: String, invalid: String?)? {
        // relative words
        if let m = Self.firstMatch(#"(大后天|后天|明天|明日|明晚|今天|今日|今晚)"#, in: text) {
            let word = m.groups[0] ?? ""
            let offset: Int = switch word {
            case "大后天": 3
            case "后天": 2
            case "明天", "明日", "明晚": 1
            default: 0
            }
            let evening = word.hasSuffix("晚")
            return (add(days: offset, to: startOfToday), evening, m.removing(from: text), nil)
        }

        // weekdays: 周三 / 本周五 / 下周一 / 下下周二 / 星期日
        if let m = Self.firstMatch(#"(下下|下|这|本)?(?:周|星期|礼拜)([一二三四五六日天1-7])"#, in: text) {
            let iso = Self.isoWeekday(m.groups[1] ?? "")
            let monday = calendar.dateInterval(of: .weekOfYear, for: startOfToday)!.start
            var date = add(days: iso - 1, to: monday)
            switch m.groups[0] {
            case "下": date = add(days: 7, to: date)
            case "下下": date = add(days: 14, to: date)
            case "这", "本": break
            default: if date < startOfToday { date = add(days: 7, to: date) }
            }
            return (date, false, m.removing(from: text), nil)
        }

        let year = calendar.component(.year, from: startOfToday)
        func result(_ match: Match, date: Date?) -> (Date?, Bool, String, String?) {
            let invalid = date == nil ? (text as NSString).substring(with: match.range) : nil
            return (date, false, match.removing(from: text), invalid)
        }

        // Explicit years are fixed, including when the date is already in the past.
        if let m = Self.firstMatch(#"(?<!\d)(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?![\d/])"#, in: text) {
            return result(m, date: exactDate(
                year: Int(m.groups[0] ?? "") ?? 0,
                month: Int(m.groups[1] ?? "") ?? 0,
                day: Int(m.groups[2] ?? "") ?? 0
            ))
        }

        // 12月25日 / 12月25号 / 12/25
        if let m = Self.firstMatch(#"(?<!\d)(\d{1,2})月(\d{1,2})[日号]?|(?<![\d/:：])(\d{1,2})/(\d{1,2})(?![\d/])"#, in: text) {
            let month = Int(m.groups[0] ?? m.groups[2] ?? "") ?? 0
            let dayOfMonth = Int(m.groups[1] ?? m.groups[3] ?? "") ?? 0
            let date = (year...year + 8).lazy
                .compactMap { exactDate(year: $0, month: month, day: dayOfMonth) }
                .first { $0 >= startOfToday }
            return result(m, date: date)
        }

        // 25号
        if let m = Self.firstMatch(#"(?<!\d)(\d{1,2})号"#, in: text), let d = Int(m.groups[0] ?? "") {
            let monthStart = calendar.dateInterval(of: .month, for: startOfToday)?.start ?? startOfToday
            let date = (0..<12).lazy.compactMap { offset -> Date? in
                guard let month = calendar.date(byAdding: .month, value: offset, to: monthStart) else { return nil }
                return exactDate(year: calendar.component(.year, from: month),
                                 month: calendar.component(.month, from: month), day: d)
            }.first { $0 >= startOfToday }
            return result(m, date: date)
        }
        return nil
    }

    private func exactDate(year: Int, month: Int, day: Int) -> Date? {
        let requested = DateComponents(year: year, month: month, day: day)
        guard year > 0, let date = calendar.date(from: requested),
              calendar.dateComponents([.year, .month, .day], from: date) == requested else { return nil }
        return date
    }

    // MARK: Time

    private func parseTime(in text: String, impliedEvening: Bool, hasDay: Bool) -> ((hour: Int, minute: Int), String)? {
        let cn = "零一二两三四五六七八九十"
        let pattern = #"(早上|上午|中午|下午|傍晚|晚上)?\s*(\d{1,2}|[\#(cn)]{1,3})(?:[:：](\d{2})|[点时](半|一刻|三刻|\d{1,2}分?|[\#(cn)]{1,3}分)?)"#
        guard let m = Self.firstMatch(pattern, in: text),
              var hour = Self.number(m.groups[1] ?? "") else { return nil }
        let period = m.groups[0]
        // A bare Chinese numeral like "一点" is usually not a time ("快一点"); require context.
        if period == nil, !hasDay, Int(m.groups[1] ?? "") == nil { return nil }
        var minute = 0
        if let mm = m.groups[2] {
            minute = Int(mm) ?? 0
        } else if let tail = m.groups[3] {
            switch tail {
            case "半": minute = 30
            case "一刻": minute = 15
            case "三刻": minute = 45
            default: minute = Self.number(tail.replacingOccurrences(of: "分", with: "")) ?? 0
            }
        }
        switch period {
        case "下午", "傍晚", "晚上":
            if hour < 12 { hour += 12 }
        case "中午":
            if hour < 3 { hour += 12 }
        case "早上", "上午":
            break
        default:
            if impliedEvening, hour < 12 { hour += 12 }
            // Work-hours heuristic: a bare "3点" most likely means 15:00.
            else if (1...7).contains(hour) { hour += 12 }
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return ((hour, minute), m.removing(from: text))
    }

    // MARK: Fallback (English etc.)

    private static func detectDate(in text: String) -> (date: Date, rest: String)? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let ns = text as NSString
        guard let match = detector.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let date = match.date else { return nil }
        return (date, ns.replacingCharacters(in: match.range, with: " "))
    }

    // MARK: Helpers

    private func add(days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date)!
    }

    static func isoWeekday(_ s: String) -> Int {
        switch s {
        case "一", "1": 1
        case "二", "2": 2
        case "三", "3": 3
        case "四", "4": 4
        case "五", "5": 5
        case "六", "6": 6
        default: 7
        }
    }

    /// Parses Arabic digits or simple Chinese numerals up to 99 (e.g. 三, 十, 十二, 二十五).
    static func number(_ s: String) -> Int? {
        if let n = Int(s) { return n }
        let digits: [Character: Int] = ["零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
                                        "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let chars = Array(s)
        guard !chars.isEmpty else { return nil }
        if let tenIndex = chars.firstIndex(of: "十") {
            let tens = tenIndex == 0 ? 1 : (chars.count > 0 ? digits[chars[0]] : nil)
            let onesPart = chars[(tenIndex + 1)...]
            let ones = onesPart.isEmpty ? 0 : (onesPart.count == 1 ? digits[onesPart.first!] : nil)
            guard let tens, let ones, tenIndex <= 1 else { return nil }
            return tens * 10 + ones
        }
        guard chars.count == 1 else { return nil }
        return digits[chars[0]]
    }

    struct Match {
        var range: NSRange
        var groups: [String?]

        func removing(from text: String) -> String {
            (text as NSString).replacingCharacters(in: range, with: " ")
        }
    }

    static func firstMatch(
        _ pattern: String,
        in text: String,
        options: NSRegularExpression.Options = []
    ) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            assertionFailure("Invalid regex: \(pattern)")
            return nil
        }
        let ns = text as NSString
        guard let result = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let groups: [String?] = (1..<max(result.numberOfRanges, 1)).map { i in
            let r = result.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
        return Match(range: result.range, groups: groups)
    }
}

// MARK: - Committing an entry

public enum QuickEntryError: LocalizedError, Equatable {
    case emptyTitle
    /// A progress log needs a project (`#项目名`).
    case projectRequired
    case invalidDate(String)
    case projectUnavailable

    public var errorDescription: String? {
        switch self {
        case .emptyTitle: "请输入内容"
        case .projectRequired: "记录进展需要指定项目"
        case let .invalidDate(value): "无效日期：\(value)"
        case .projectUnavailable: "无法打开所选项目，请刷新后重试。"
        }
    }
}

public enum QuickEntryResult {
    case task(TaskItem)
    case meeting(Meeting)
    case progressLog(ProgressLog)
}

public enum QuickEntryService {

    /// The caller supplies a context dedicated to this capture.
    public static func save(
        _ entry: QuickEntry, in context: ModelContext, defaultProjectID: UUID? = nil
    ) throws -> QuickEntryResult {
        do {
            var defaultProject: Project?
            if let id = defaultProjectID, entry.projectName == nil {
                var descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                guard let project = try context.fetch(descriptor).first else { throw QuickEntryError.projectUnavailable }
                defaultProject = project
            }
            let result = try commit(entry, in: context, defaultProject: defaultProject)
            try context.save()
            return result
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Finds a project by name: exact (case-insensitive) match first, then substring match.
    public static func findProject(named name: String, in context: ModelContext) throws -> Project? {
        let projects = try context.fetch(FetchDescriptor<Project>())
        return projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? projects.first { $0.name.localizedCaseInsensitiveContains(name) }
    }

    @discardableResult
    public static func commit(
        _ entry: QuickEntry,
        in context: ModelContext,
        defaultProject: Project? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> QuickEntryResult {
        if let invalidDate = entry.invalidDate { throw QuickEntryError.invalidDate(invalidDate) }
        var title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw QuickEntryError.emptyTitle }

        var project: Project? = defaultProject
        if let name = entry.projectName {
            project = try findProject(named: name, in: context)
            // Keep an unknown tag visible instead of silently dropping it.
            if project == nil { title += " #\(name)" }
        }

        switch entry.kind {
        case .task:
            let task = TaskItem(
                title: title,
                priority: entry.priority ?? .medium,
                project: project
            )
            task.schedule(on: entry.date, hasTime: entry.hasTime, calendar: calendar)
            context.insert(task)
            return .task(task)

        case .meeting:
            let start = meetingStart(for: entry, now: now, calendar: calendar)
            let meeting = Meeting(title: title, startDate: start, project: project)
            context.insert(meeting)
            return .meeting(meeting)

        case .progressLog:
            guard let project else { throw QuickEntryError.projectRequired }
            let log = ProgressLog(content: title, date: entry.date ?? now, project: project)
            context.insert(log)
            project.touch()
            return .progressLog(log)
        }
    }

    public static func meetingStart(
        for entry: QuickEntry, now: Date = Date(), calendar: Calendar = .current
    ) -> Date {
        guard let date = entry.date else { return nextFullHour(after: now, calendar: calendar) }
        if entry.hasTime { return date }
        let morning = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: date) ?? date
        return calendar.isDate(date, inSameDayAs: now) && morning < now
            ? nextFullHour(after: now, calendar: calendar)
            : morning
    }

    static func nextFullHour(after date: Date, calendar: Calendar) -> Date {
        let hourStart = calendar.dateInterval(of: .hour, for: date)!.start
        return calendar.date(byAdding: .hour, value: 1, to: hourStart)!
    }
}
