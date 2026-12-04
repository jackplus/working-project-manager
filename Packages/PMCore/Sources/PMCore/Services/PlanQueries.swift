import Foundation
import SwiftData

/// Fetch descriptors plus pure in-memory planning logic shared by the app and widgets.
///
/// Date bucketing is done in Swift rather than in `#Predicate` so it is easy to test and
/// is not limited by what SwiftData can translate. A personal dataset is small enough.
public enum PlanQueries {

    // MARK: Fetch descriptors

    public static func openTasks() -> FetchDescriptor<TaskItem> {
        let todo = TaskStatus.todo.rawValue
        let doing = TaskStatus.doing.rawValue
        return FetchDescriptor(
            predicate: #Predicate { $0.statusRaw == todo || $0.statusRaw == doing },
            sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]
        )
    }

    public static func tasksCompleted(since start: Date) -> FetchDescriptor<TaskItem> {
        let done = TaskStatus.done.rawValue
        let distantPast = Date.distantPast
        return FetchDescriptor(
            predicate: #Predicate { $0.statusRaw == done && ($0.completedAt ?? distantPast) >= start },
            sortBy: [SortDescriptor(\.completedAt, order: .reverse)]
        )
    }

    public static func currentTask() -> FetchDescriptor<TaskItem> {
        var descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { $0.isCurrent == true },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return descriptor
    }

    /// Planned meetings that have not ended yet, soonest first.
    public static func upcomingMeetings(after now: Date = Date(), limit: Int? = nil) -> FetchDescriptor<Meeting> {
        let planned = MeetingStatus.planned.rawValue
        // Keep meetings that started up to 4h ago so an in-progress meeting stays visible.
        let threshold = now.addingTimeInterval(-4 * 3600)
        var descriptor = FetchDescriptor<Meeting>(
            predicate: #Predicate { $0.statusRaw == planned && $0.startDate >= threshold },
            sortBy: [SortDescriptor(\.startDate)]
        )
        descriptor.fetchLimit = limit
        return descriptor
    }

    public static func meetings(from start: Date, to end: Date) -> FetchDescriptor<Meeting> {
        let cancelled = MeetingStatus.cancelled.rawValue
        return FetchDescriptor(
            predicate: #Predicate { $0.statusRaw != cancelled && $0.startDate >= start && $0.startDate < end },
            sortBy: [SortDescriptor(\.startDate)]
        )
    }

    public static func openProjects() -> FetchDescriptor<Project> {
        let done = ProjectStatus.done.rawValue
        let archived = ProjectStatus.archived.rawValue
        return FetchDescriptor(
            predicate: #Predicate { $0.statusRaw != done && $0.statusRaw != archived },
            sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]
        )
    }

    /// The next meeting that has not ended yet.
    public static func nextMeeting(in context: ModelContext, now: Date = Date()) throws -> Meeting? {
        try context.fetch(upcomingMeetings(after: now)).first { $0.endDate > now }
    }

    // MARK: In-memory planning

    public struct TodayPlan {
        public var current: TaskItem?
        /// Deadline already passed.
        public var overdue: [TaskItem]
        /// Planned for today, or planned earlier and not finished (carried over), or due today.
        public var today: [TaskItem]
    }

    public struct DayPlan: Identifiable {
        public var date: Date
        public var tasks: [TaskItem]
        public var meetings: [Meeting]
        public var id: Date { date }
    }

    /// Splits open tasks into the Today view buckets.
    public static func today(openTasks: [TaskItem], now: Date = Date(), calendar: Calendar = .current) -> TodayPlan {
        let startOfToday = calendar.startOfDay(for: now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday)!
        var overdue: [TaskItem] = []
        var today: [TaskItem] = []
        for task in openTasks where task.isOpen && !task.isCurrent {
            if let due = task.dueDate, due < startOfToday {
                overdue.append(task)
            } else if let scheduled = task.scheduledDate, scheduled < endOfToday {
                today.append(task)
            } else if let due = task.dueDate, due < endOfToday {
                today.append(task)
            }
        }
        let current = openTasks.first { $0.isCurrent && $0.isOpen }
        return TodayPlan(current: current, overdue: sorted(overdue), today: sorted(today))
    }

    /// Open tasks with no project and no date (excluding the one being worked on).
    public static func inbox(openTasks: [TaskItem]) -> [TaskItem] {
        openTasks.filter { $0.isOpen && !$0.isCurrent && $0.isInInbox }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// The 7 days of the (Monday-based) week containing `date`.
    public static func weekDays(containing date: Date, calendar: Calendar = .current) -> [Date] {
        var calendar = calendar
        calendar.firstWeekday = 2
        let start = calendar.dateInterval(of: .weekOfYear, for: date)!.start
        return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }

    /// Groups tasks and meetings onto the given days by their plan date.
    public static func week(
        days: [Date],
        tasks: [TaskItem],
        meetings: [Meeting],
        calendar: Calendar = .current
    ) -> [DayPlan] {
        days.map { day in
            DayPlan(
                date: day,
                tasks: sorted(tasks.filter { task in
                    guard let date = task.planDate else { return false }
                    return calendar.isDate(date, inSameDayAs: day)
                }),
                meetings: meetings
                    .filter { $0.status != .cancelled && calendar.isDate($0.startDate, inSameDayAs: day) }
                    .sorted { $0.startDate < $1.startDate }
            )
        }
    }

    /// Current first, then higher priority, then earlier date, then manual order.
    public static func sorted(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.sorted { a, b in
            if a.isCurrent != b.isCurrent { return a.isCurrent }
            if a.priority != b.priority { return a.priority > b.priority }
            let da = a.planDate ?? .distantFuture
            let db = b.planDate ?? .distantFuture
            if da != db { return da < db }
            if a.sortIndex != b.sortIndex { return a.sortIndex < b.sortIndex }
            return a.createdAt < b.createdAt
        }
    }
}
