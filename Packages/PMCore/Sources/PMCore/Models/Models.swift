import Foundation
import SwiftData

// CloudKit-compatible SwiftData models.
// Rules (must hold for every future change, too):
//  - every stored property is optional or has a default value
//  - no @Attribute(.unique)
//  - every relationship is optional; ordering uses `sortIndex`
//  - schema changes are additive only once deployed to CloudKit production

@Model
public final class Project {
    public var id: UUID = UUID()
    public var name: String = ""
    public var summary: String = ""
    public var statusRaw: String = ProjectStatus.active.rawValue
    public var priorityRaw: Int = Priority.medium.rawValue
    public var colorHex: String = "#4F7DF3"
    public var icon: String = "folder"
    public var startDate: Date?
    public var targetDate: Date?
    public var progressModeRaw: String = ProgressMode.automatic.rawValue
    /// 0...1, used when `progressMode == .manual`.
    public var manualProgress: Double = 0
    public var sortIndex: Double = 0
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \TaskItem.project)
    public var tasks: [TaskItem]? = []
    @Relationship(deleteRule: .cascade, inverse: \Milestone.project)
    public var milestones: [Milestone]? = []
    @Relationship(deleteRule: .cascade, inverse: \ProgressLog.project)
    public var logs: [ProgressLog]? = []
    @Relationship(deleteRule: .nullify, inverse: \Meeting.project)
    public var meetings: [Meeting]? = []

    public init(
        name: String,
        summary: String = "",
        status: ProjectStatus = .active,
        priority: Priority = .medium,
        colorHex: String = "#4F7DF3",
        icon: String = "folder",
        startDate: Date? = nil,
        targetDate: Date? = nil
    ) {
        self.name = name
        self.summary = summary
        self.statusRaw = status.rawValue
        self.priorityRaw = priority.rawValue
        self.colorHex = colorHex
        self.icon = icon
        self.startDate = startDate
        self.targetDate = targetDate
    }

    public var status: ProjectStatus {
        get { ProjectStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue; touch() }
    }

    public var priority: Priority {
        get { Priority(rawValue: priorityRaw) ?? .medium }
        set { priorityRaw = newValue.rawValue; touch() }
    }

    public var progressMode: ProgressMode {
        get { ProgressMode(rawValue: progressModeRaw) ?? .automatic }
        set { progressModeRaw = newValue.rawValue; touch() }
    }

    public var progress: Double { ProgressCalculator.progress(for: self) }

    public func touch() { updatedAt = Date() }
}

@Model
public final class Milestone {
    public var id: UUID = UUID()
    public var title: String = ""
    public var dueDate: Date?
    public var isDone: Bool = false
    public var sortIndex: Double = 0
    public var createdAt: Date = Date()

    public var project: Project?
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.milestone)
    public var tasks: [TaskItem]? = []

    public init(title: String, dueDate: Date? = nil, project: Project? = nil) {
        self.title = title
        self.dueDate = dueDate
        self.project = project
    }
}

@Model
public final class TaskItem {
    public var id: UUID = UUID()
    public var title: String = ""
    public var notes: String = ""
    public var statusRaw: String = TaskStatus.todo.rawValue
    public var priorityRaw: Int = Priority.medium.rawValue
    /// The day the task is planned to be worked on.
    public private(set) var scheduledDate: Date?
    /// Hard deadline.
    public private(set) var dueDate: Date?
    public private(set) var scheduledDay: Int?
    public private(set) var dueDay: Int?
    public var completedAt: Date?
    /// The single "what I'm doing right now" task. See `CurrentTaskService`.
    public var isCurrent: Bool = false
    public var currentStartedAt: Date?
    public var sortIndex: Double = 0
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public var project: Project?
    public var milestone: Milestone?
    /// Set when the task was created as an action item of a meeting.
    public var sourceMeeting: Meeting?
    /// Original text of a generated action item, independent of its editable title.
    public var sourceActionItemTitle: String?

    public init(
        title: String,
        notes: String = "",
        priority: Priority = .medium,
        scheduledDate: Date? = nil,
        dueDate: Date? = nil,
        project: Project? = nil
    ) {
        self.title = title
        self.notes = notes
        self.priorityRaw = priority.rawValue
        self.scheduledDate = scheduledDate
        self.dueDate = dueDate
        self.project = project
    }

    public var status: TaskStatus {
        get { TaskStatus(rawValue: statusRaw) ?? .todo }
        set {
            statusRaw = newValue.rawValue
            completedAt = newValue == .done ? (completedAt ?? Date()) : nil
            if !newValue.isOpen { isCurrent = false }
            touch()
        }
    }

    public var priority: Priority {
        get { Priority(rawValue: priorityRaw) ?? .medium }
        set { priorityRaw = newValue.rawValue; touch() }
    }

    public var isOpen: Bool { status.isOpen }

    /// Date used to place the task on a calendar day: planned day first, then deadline.
    public var planDate: Date? { planDate(in: .current) }

    public func planDate(in calendar: Calendar) -> Date? {
        scheduledDate(in: calendar) ?? dueDate(in: calendar)
    }

    public func scheduledDate(in calendar: Calendar) -> Date? {
        Self.localDate(for: scheduledDay, in: calendar) ?? scheduledDate
    }

    public func dueDate(in calendar: Calendar) -> Date? {
        Self.localDate(for: dueDay, in: calendar) ?? dueDate
    }

    public var hasScheduledTime: Bool {
        guard scheduledDay == nil, let scheduledDate else { return false }
        return scheduledDate != Calendar.current.startOfDay(for: scheduledDate)
    }

    public func schedule(on date: Date?, hasTime: Bool = false, calendar: Calendar = .current) {
        scheduledDate = date
        scheduledDay = hasTime ? nil : date.map { Self.dayKey(for: $0, in: calendar) }
        touch()
    }

    public func setDueDay(_ date: Date?, calendar: Calendar = .current) {
        dueDate = date
        dueDay = date.map { Self.dayKey(for: $0, in: calendar) }
        touch()
    }

    // Persist date-only selections as Gregorian days. Existing timestamps remain readable.
    private static func dayKey(for date: Date, in calendar: Calendar) -> Int {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    private static func localDate(for day: Int?, in calendar: Calendar) -> Date? {
        guard let day else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: day / 10_000, month: day / 100 % 100, day: day % 100))
    }

    /// No project and no date: captured but not organized yet.
    public var isUnfiled: Bool { project == nil && scheduledDate == nil && dueDate == nil }

    public func touch() { updatedAt = Date() }
}

/// A stop survives deletion of the task and arrives independently of task records.
@Model
public final class FocusStop {
    public var date: Date = Date()

    public init(date: Date) {
        self.date = date
    }
}

@Model
public final class Meeting {
    public var id: UUID = UUID()
    public var title: String = ""
    public var startDate: Date = Date()
    public var durationMinutes: Int = 30
    /// Free text, e.g. "张三, 李四".
    public var participants: String = ""
    /// Room or video link.
    public var location: String = ""
    public var agenda: String = ""
    /// Minutes / notes, Markdown.
    public var notes: String = ""
    public var statusRaw: String = MeetingStatus.planned.rawValue
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public var project: Project?
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.sourceMeeting)
    public var actionItems: [TaskItem]? = []

    public init(
        title: String,
        startDate: Date,
        durationMinutes: Int = 30,
        participants: String = "",
        location: String = "",
        agenda: String = "",
        project: Project? = nil
    ) {
        self.title = title
        self.startDate = startDate
        self.durationMinutes = durationMinutes
        self.participants = participants
        self.location = location
        self.agenda = agenda
        self.project = project
    }

    public var status: MeetingStatus {
        get { MeetingStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue; touch() }
    }

    public var endDate: Date { startDate.addingTimeInterval(TimeInterval(durationMinutes * 60)) }

    public func touch() { updatedAt = Date() }
}

@Model
public final class ProgressLog {
    public var id: UUID = UUID()
    public var date: Date = Date()
    /// Markdown.
    public var content: String = ""
    /// Project progress (0...1) captured when the log was written.
    public var progressSnapshot: Double?

    public var project: Project?

    public init(content: String, date: Date = Date(), project: Project? = nil) {
        self.content = content
        self.date = date
        self.project = project
        self.progressSnapshot = project.map { ProgressCalculator.progress(for: $0) }
    }
}
