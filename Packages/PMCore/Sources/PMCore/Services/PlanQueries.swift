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

    public static func completedTasks() -> FetchDescriptor<TaskItem> {
        let done = TaskStatus.done.rawValue
        return FetchDescriptor(
            predicate: #Predicate { $0.statusRaw == done },
            sortBy: [SortDescriptor(\.completedAt, order: .reverse)]
        )
    }

    public static func currentTasks() -> FetchDescriptor<TaskItem> {
        FetchDescriptor(predicate: #Predicate { $0.isCurrent == true })
    }

    public static func latestFocusStop() -> FetchDescriptor<FocusStop> {
        var descriptor = FetchDescriptor<FocusStop>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return descriptor
    }

    public static func plannedMeetings() -> FetchDescriptor<Meeting> {
        let planned = MeetingStatus.planned.rawValue
        return FetchDescriptor(
            predicate: #Predicate { $0.statusRaw == planned },
            sortBy: [SortDescriptor(\.startDate)]
        )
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
        try context.fetch(plannedMeetings()).first { $0.endDate > now }
    }

    /// Filters meetings already sorted by start time.
    public static func liveMeetings(_ meetings: [Meeting], now: Date) -> [Meeting] {
        meetings.filter { $0.status == .planned && $0.endDate > now }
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
    public static func today(
        openTasks: [TaskItem], now: Date = Date(), calendar: Calendar = .current, stoppedAt: Date? = nil
    ) -> TodayPlan {
        let startOfToday = calendar.startOfDay(for: now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday)!
        var overdue: [TaskItem] = []
        var today: [TaskItem] = []
        let current = CurrentTaskService.current(in: openTasks, stoppedAt: stoppedAt)
        for task in MeetingService.visibleTasks(openTasks) where task.isOpen && task.id != current?.id {
            if let due = task.dueDate(in: calendar), due < startOfToday {
                overdue.append(task)
            } else if let scheduled = task.scheduledDate(in: calendar), scheduled < endOfToday {
                today.append(task)
            } else if let due = task.dueDate(in: calendar), due < endOfToday {
                today.append(task)
            }
        }
        return TodayPlan(
            current: current, overdue: sorted(overdue, calendar: calendar, current: nil),
            today: sorted(today, calendar: calendar, current: nil)
        )
    }

    /// Open tasks with no project and no date (excluding the one being worked on).
    public static func unfiled(openTasks: [TaskItem], stoppedAt: Date? = nil) -> [TaskItem] {
        let current = CurrentTaskService.current(in: openTasks, stoppedAt: stoppedAt)
        return MeetingService.visibleTasks(openTasks).filter { $0.isOpen && $0.id != current?.id && $0.isUnfiled }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Time buckets for the task list, in display order.
    public enum TaskBucket: String, CaseIterable, Sendable {
        case overdue, today, tomorrow, thisWeek, nextWeek, later, unscheduled

        public var title: String {
            switch self {
            case .overdue: "已逾期"
            case .today: "今天"
            case .tomorrow: "明天"
            case .thisWeek: "本周"
            case .nextWeek: "下周"
            case .later: "以后"
            case .unscheduled: "未安排"
            }
        }
    }

    public struct TaskGroup: Identifiable {
        public var bucket: TaskBucket
        public var tasks: [TaskItem]
        public var id: TaskBucket { bucket }
    }

    /// Open tasks grouped by when they need attention: overdue, today (including carried-over),
    /// tomorrow, the rest of this week, next week, later, and no date. Empty groups are omitted.
    /// A task with both dates is placed by the earlier one, matching the Today view.
    public static func timeline(
        openTasks: [TaskItem], now: Date = Date(), calendar: Calendar = .current, stoppedAt: Date? = nil
    ) -> [TaskGroup] {
        let current = CurrentTaskService.current(in: openTasks, stoppedAt: stoppedAt)
        let startOfToday = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday)!
        let dayAfter = calendar.date(byAdding: .day, value: 2, to: startOfToday)!
        let nextWeek = calendar.date(byAdding: .day, value: 7, to: startOfWeek(containing: now, calendar: calendar))!
        let weekAfter = calendar.date(byAdding: .day, value: 7, to: nextWeek)!

        var buckets: [TaskBucket: [TaskItem]] = [:]
        for task in MeetingService.visibleTasks(openTasks) where task.isOpen {
            let due = task.dueDate(in: calendar)
            let key = [task.scheduledDate(in: calendar), due].compactMap { $0 }.min()
            let bucket: TaskBucket
            if let due, due < startOfToday {
                bucket = .overdue
            } else if let key {
                bucket = key < tomorrow ? .today
                    : key < dayAfter ? .tomorrow
                    : key < nextWeek ? .thisWeek
                    : key < weekAfter ? .nextWeek
                    : .later
            } else {
                bucket = .unscheduled
            }
            buckets[bucket, default: []].append(task)
        }
        return TaskBucket.allCases.compactMap { bucket in
            guard let tasks = buckets[bucket], !tasks.isEmpty else { return nil }
            return TaskGroup(bucket: bucket, tasks: sorted(tasks, calendar: calendar, current: current))
        }
    }

    /// The 7 days of the (Monday-based) week containing `date`.
    public static func weekDays(containing date: Date, calendar: Calendar = .current) -> [Date] {
        let start = startOfWeek(containing: date, calendar: calendar)
        return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }

    public static func startOfWeek(containing date: Date, calendar: Calendar = .current) -> Date {
        var calendar = calendar
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: .weekOfYear, for: date)!.start
    }

    /// Groups tasks and meetings onto the given days by their plan date.
    public static func week(
        days: [Date],
        tasks: [TaskItem],
        meetings: [Meeting],
        calendar: Calendar = .current,
        stoppedAt: Date? = nil
    ) -> [DayPlan] {
        let current = CurrentTaskService.current(in: tasks, stoppedAt: stoppedAt)
        let visibleTasks = MeetingService.visibleTasks(tasks)
        return days.map { day in
            DayPlan(
                date: day,
                tasks: sorted(visibleTasks.filter { task in
                    guard let date = task.planDate(in: calendar) else { return false }
                    return calendar.isDate(date, inSameDayAs: day)
                }, calendar: calendar, current: current),
                meetings: meetings
                    .filter { $0.status != .cancelled && calendar.isDate($0.startDate, inSameDayAs: day) }
                    .sorted { $0.startDate < $1.startDate }
            )
        }
    }

    /// Current first, then higher priority, then earlier date, then manual order.
    public static func sorted(
        _ tasks: [TaskItem], calendar: Calendar = .current, stoppedAt: Date? = nil
    ) -> [TaskItem] {
        sorted(
            MeetingService.visibleTasks(tasks), calendar: calendar,
            current: CurrentTaskService.current(in: tasks, stoppedAt: stoppedAt)
        )
    }

    private static func sorted(_ tasks: [TaskItem], calendar: Calendar, current: TaskItem?) -> [TaskItem] {
        tasks.sorted { a, b in
            let aCurrent = a.id == current?.id
            let bCurrent = b.id == current?.id
            if aCurrent != bCurrent { return aCurrent }
            if a.priority != b.priority { return a.priority > b.priority }
            let da = a.planDate(in: calendar) ?? .distantFuture
            let db = b.planDate(in: calendar) ?? .distantFuture
            if da != db { return da < db }
            if a.sortIndex != b.sortIndex { return a.sortIndex < b.sortIndex }
            return a.createdAt < b.createdAt
        }
    }
}
