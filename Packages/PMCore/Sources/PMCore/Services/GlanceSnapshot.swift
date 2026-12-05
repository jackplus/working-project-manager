import Foundation
import SwiftData

/// Plain-value summary of "what matters right now", built from the store for widgets,
/// the Mac menu bar panel and Siri answers. Value types only, so it can cross process
/// and actor boundaries (WidgetKit timeline entries must be `Sendable`).
public struct GlanceSnapshot: Sendable, Equatable {

    public struct TaskInfo: Sendable, Equatable, Identifiable {
        public var id: UUID
        public var title: String
        public var projectName: String?
        public var projectColorHex: String?
        public var isCurrent: Bool
        public var isOverdue: Bool
        public var isHighPriority: Bool
        /// Scheduled day (or due day) used for display.
        public var planDate: Date?
        public var hasTime: Bool

        public init(id: UUID, title: String, projectName: String? = nil, projectColorHex: String? = nil,
                    isCurrent: Bool = false, isOverdue: Bool = false, isHighPriority: Bool = false,
                    planDate: Date? = nil, hasTime: Bool = false) {
            self.id = id
            self.title = title
            self.projectName = projectName
            self.projectColorHex = projectColorHex
            self.isCurrent = isCurrent
            self.isOverdue = isOverdue
            self.isHighPriority = isHighPriority
            self.planDate = planDate
            self.hasTime = hasTime
        }
    }

    public struct MeetingInfo: Sendable, Equatable, Identifiable {
        public var id: UUID
        public var title: String
        public var start: Date
        public var end: Date
        public var participants: String
        public var location: String
        public var projectName: String?
        public var projectColorHex: String?

        public init(id: UUID, title: String, start: Date, end: Date, participants: String = "",
                    location: String = "", projectName: String? = nil, projectColorHex: String? = nil) {
            self.id = id
            self.title = title
            self.start = start
            self.end = end
            self.participants = participants
            self.location = location
            self.projectName = projectName
            self.projectColorHex = projectColorHex
        }

        public func isLive(at date: Date) -> Bool { start <= date && date < end }
    }

    public var date: Date
    /// The task being worked on right now.
    public var current: TaskInfo?
    /// What to pick up next when nothing is current: first overdue task, else first task for today.
    public var suggestion: TaskInfo?
    /// The meeting in progress, or the next one that has not ended.
    public var nextMeeting: MeetingInfo?
    /// Meetings that have not ended yet and start today (including `nextMeeting`).
    public var meetingsLeftToday: Int
    /// Current task first, then overdue, then today's tasks.
    public var todayTasks: [TaskInfo]
    /// When the content changes on its own (a meeting starts or ends, the day rolls over).
    public var nextChange: Date

    public init(date: Date, current: TaskInfo? = nil, suggestion: TaskInfo? = nil,
                nextMeeting: MeetingInfo? = nil, meetingsLeftToday: Int = 0,
                todayTasks: [TaskInfo] = [], nextChange: Date) {
        self.date = date
        self.current = current
        self.suggestion = suggestion
        self.nextMeeting = nextMeeting
        self.meetingsLeftToday = meetingsLeftToday
        self.todayTasks = todayTasks
        self.nextChange = nextChange
    }

    /// Open tasks for today that are not the current one.
    public var remainingCount: Int { todayTasks.filter { !$0.isCurrent }.count }

    public static func make(
        in context: ModelContext,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> GlanceSnapshot {
        let open = try context.fetch(PlanQueries.openTasks())
        let plan = PlanQueries.today(
            openTasks: open, now: now, calendar: calendar, stoppedAt: try CurrentTaskService.stoppedAt(in: context)
        )
        let startOfToday = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday)!

        func info(_ task: TaskItem, overdue: Bool = false) -> TaskInfo {
            TaskInfo(
                id: task.id,
                title: task.title,
                projectName: task.project?.name,
                projectColorHex: task.project?.colorHex,
                isCurrent: task.id == plan.current?.id,
                isOverdue: overdue,
                isHighPriority: task.priority == .high,
                planDate: task.planDate(in: calendar),
                hasTime: task.hasScheduledTime
            )
        }

        let current = plan.current.map { info($0) }
        let overdue = plan.overdue.map { info($0, overdue: true) }
        let today = plan.today.map { info($0) }
        let todayTasks = (current.map { [$0] } ?? []) + overdue + today

        let meetings = PlanQueries.liveMeetings(try context.fetch(PlanQueries.plannedMeetings()), now: now)
        let next = meetings.first.map { m in
            MeetingInfo(id: m.id, title: m.title, start: m.startDate, end: m.endDate,
                        participants: m.participants, location: m.location,
                        projectName: m.project?.name, projectColorHex: m.project?.colorHex)
        }
        let leftToday = meetings.filter { $0.startDate < tomorrow }.count

        // Refresh when the next meeting starts or ends (whichever comes first), or at midnight.
        var nextChange = tomorrow
        if let next {
            nextChange = min(nextChange, next.start > now ? next.start : next.end)
        }

        return GlanceSnapshot(
            date: now,
            current: current,
            suggestion: current == nil ? (overdue.first ?? today.first) : nil,
            nextMeeting: next,
            meetingsLeftToday: leftToday,
            todayTasks: todayTasks,
            nextChange: nextChange
        )
    }

    /// Shown in the widget gallery and while loading.
    public static func placeholder(now: Date = Date()) -> GlanceSnapshot {
        let task = TaskInfo(id: UUID(), title: "整理本周项目进展", projectName: "working PM",
                            projectColorHex: "#4F7DF3", isCurrent: true)
        return GlanceSnapshot(
            date: now,
            current: task,
            nextMeeting: MeetingInfo(id: UUID(), title: "需求评审", start: now.addingTimeInterval(45 * 60),
                                     end: now.addingTimeInterval(105 * 60), participants: "产品、设计"),
            meetingsLeftToday: 2,
            todayTasks: [
                task,
                TaskInfo(id: UUID(), title: "回复合作方邮件", isHighPriority: true),
                TaskInfo(id: UUID(), title: "准备周会材料", projectName: "官网改版", projectColorHex: "#F2994A"),
                TaskInfo(id: UUID(), title: "预订下周出差机票"),
            ],
            nextChange: now.addingTimeInterval(3600)
        )
    }
}
