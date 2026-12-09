import Foundation
import SwiftData

/// Keeps exactly one task marked as "what I'm doing right now".
public enum CurrentTaskService {

    public static func current(in context: ModelContext) throws -> TaskItem? {
        current(in: try context.fetch(PlanQueries.currentTasks()), stoppedAt: try stoppedAt(in: context))
    }

    public static func stoppedAt(in context: ModelContext) throws -> Date? {
        try context.fetch(PlanQueries.latestFocusStop()).first?.date
    }

    public static func current(in tasks: [TaskItem], stoppedAt: Date?) -> TaskItem? {
        MeetingService.visibleTasks(tasks).filter {
            $0.isCurrent && $0.isOpen && startDate(for: $0) > (stoppedAt ?? .distantPast)
        }.min {
            let first = startDate(for: $0)
            let second = startDate(for: $1)
            return first == second ? $0.id.uuidString < $1.id.uuidString : first > second
        }
    }

    private static func startDate(for task: TaskItem) -> Date {
        task.currentStartedAt ?? task.updatedAt
    }

    /// Makes `task` the current task and puts any previous current task back to todo.
    public static func start(_ task: TaskItem, in context: ModelContext, now: Date = Date()) throws {
        guard task.isOpen else { return }
        let others = try context.fetch(PlanQueries.currentTasks())
        let newest = max(try stoppedAt(in: context) ?? .distantPast, others.map(startDate).max() ?? .distantPast)
        for other in others where other.persistentModelID != task.persistentModelID {
            clear(other)
        }
        task.status = .doing
        task.isCurrent = true
        task.currentStartedAt = max(now, newest.addingTimeInterval(0.001))
    }

    /// Stops working on `task` without finishing it.
    public static func pause(_ task: TaskItem, in context: ModelContext, now: Date = Date()) throws {
        try stopIfCurrent(task, in: context, now: now)
    }

    /// Records an explicit stop before completion, a status change, or deletion.
    public static func stopIfCurrent(_ task: TaskItem, in context: ModelContext, now: Date = Date()) throws {
        let candidates = try context.fetch(PlanQueries.currentTasks())
        let stoppedAt = try stoppedAt(in: context)
        guard current(in: candidates, stoppedAt: stoppedAt)?.persistentModelID == task.persistentModelID else { return }
        context.insert(FocusStop(date: max(now, startDate(for: task).addingTimeInterval(0.001))))
        for candidate in candidates { clear(candidate) }
    }

    private static func clear(_ task: TaskItem) {
        task.isCurrent = false
        if task.status == .doing { task.status = .todo }
    }

    /// Marks `task` done and returns a suggestion for what to do next (not started automatically).
    @discardableResult
    public static func complete(
        _ task: TaskItem,
        in context: ModelContext,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> TaskItem? {
        guard task.isOpen else { return nil }
        try stopIfCurrent(task, in: context, now: now)
        task.status = .done
        task.completedAt = now
        let open = try context.fetch(PlanQueries.openTasks())
        let plan = PlanQueries.today(openTasks: open, now: now, calendar: calendar, stoppedAt: try stoppedAt(in: context))
        return plan.overdue.first ?? plan.today.first
    }
}

public enum MeetingService {

    /// Identical offline copies share one visible row. If their edits diverge,
    /// keep the edited variants and suppress any copy that was never changed.
    public static func visibleTasks(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.filter { visibleActionItem(for: $0).id == $0.id }
    }

    public static func visibleActionItem(for task: TaskItem) -> TaskItem {
        let peers = generatedPeers(of: task)
        guard peers.count > 1 else { return task }
        let state = ActionState(task)
        let equivalent = peers.filter { ActionState($0) == state }
        let edited = peers.filter { !isUnchanged($0) }
        let choices = isUnchanged(task) && !edited.isEmpty ? edited : equivalent
        return choices.min { $0.id.uuidString < $1.id.uuidString } ?? task
    }

    /// Removes known redundant copies alongside a task the user explicitly deletes.
    public static func deleteTask(_ task: TaskItem, in context: ModelContext) {
        let duplicates = generatedPeers(of: task).filter {
            $0.id != task.id && visibleActionItem(for: $0).id == task.id
        }
        for duplicate in duplicates { context.delete(duplicate) }
        context.delete(task)
    }

    /// Retains each distinct action item when its meeting is removed.
    public static func deleteMeeting(_ meeting: Meeting, in context: ModelContext) {
        let items = meeting.actionItems ?? []
        let visibleIDs = Set(visibleTasks(items).map(\.id))
        for item in items where !visibleIDs.contains(item.id) { context.delete(item) }
        context.delete(meeting)
    }

    private static func generatedPeers(of task: TaskItem) -> [TaskItem] {
        guard let origin = task.sourceActionItemTitle else { return [] }
        return (task.sourceMeeting?.actionItems ?? []).filter {
            !$0.isDeleted && $0.sourceActionItemTitle == origin
        }
    }

    private static func isUnchanged(_ task: TaskItem) -> Bool {
        task.title == task.sourceActionItemTitle && task.notes.isEmpty && task.status == .todo &&
            !task.isCurrent && task.currentStartedAt == nil && task.priority == .medium &&
            task.scheduledDate == nil && task.dueDate == nil && task.milestone == nil &&
            task.sortIndex == 0 && task.project?.id == task.sourceMeeting?.project?.id
    }

    private struct ActionState: Equatable {
        let title: String
        let notes: String
        let status: TaskStatus
        let priority: Priority
        let scheduledDate: Date?
        let dueDate: Date?
        let scheduledDay: Int?
        let dueDay: Int?
        let completedAt: Date?
        let isCurrent: Bool
        let currentStartedAt: Date?
        let sortIndex: Double
        let projectID: UUID?
        let milestoneID: UUID?

        init(_ task: TaskItem) {
            title = task.title
            notes = task.notes
            status = task.status
            priority = task.priority
            scheduledDate = task.scheduledDate
            dueDate = task.dueDate
            scheduledDay = task.scheduledDay
            dueDay = task.dueDay
            completedAt = task.completedAt
            isCurrent = task.isCurrent
            currentStartedAt = task.currentStartedAt
            sortIndex = task.sortIndex
            projectID = task.project?.id
            milestoneID = task.milestone?.id
        }
    }

    /// Moves a meeting to another project (or none). Its open action items follow when they
    /// were in the meeting's old project or in none, so the meeting and its follow-ups stay together.
    public static func setProject(_ project: Project?, for meeting: Meeting) {
        let old = meeting.project
        guard old?.id != project?.id else { return }
        for task in meeting.actionItems ?? [] where task.isOpen && (task.project == nil || task.project?.id == old?.id) {
            task.project = project
            if task.milestone?.project?.id != project?.id { task.milestone = nil }
            task.touch()
        }
        meeting.project = project
        meeting.touch()
    }

    /// Re-links or unlinks a task's source meeting, removing any coalesced offline duplicates
    /// in the old meeting so they do not resurface when this task detaches.
    public static func setMeeting(_ meeting: Meeting?, for task: TaskItem, in context: ModelContext) {
        let old = task.sourceMeeting
        let duplicates = generatedPeers(of: task).filter {
            $0.id != task.id && visibleActionItem(for: $0).id == task.id
        }
        for duplicate in duplicates { context.delete(duplicate) }
        // A task re-linked by hand is no longer the copy of a checklist line.
        task.sourceActionItemTitle = nil
        task.sourceMeeting = meeting
        old?.touch()
        meeting?.touch()
    }

    /// Creates an action item for a meeting; it inherits the meeting's project.
    @discardableResult
    public static func addActionItem(
        _ title: String,
        to meeting: Meeting,
        dueDate: Date? = nil,
        in context: ModelContext
    ) -> TaskItem {
        let task = TaskItem(title: title, dueDate: dueDate, project: meeting.project)
        task.sourceMeeting = meeting
        context.insert(task)
        meeting.touch()
        return task
    }

    /// Unchecked Markdown checklist items in the notes ("- [ ] xxx") or lines starting
    /// with "TODO"/"行动项"/"待办".
    public static func actionItemTitles(inNotes notes: String) -> [String] {
        let prefixes = ["- [ ]", "* [ ]", "TODO:", "TODO：", "TODO", "行动项:", "行动项：", "待办:", "待办："]
        return notes.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let prefix = prefixes.first(where: { line.hasPrefix($0) }) else { return nil }
            let title = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? nil : title
        }
    }

    /// Preserves the link to a checklist line when an older action item is renamed.
    public static func preserveActionItemOrigin(for task: TaskItem) {
        guard task.sourceActionItemTitle == nil, let meeting = task.sourceMeeting,
              actionItemTitles(inNotes: meeting.notes).contains(task.title) else { return }
        task.sourceActionItemTitle = task.title
    }

    /// Turns each previously ungenerated checklist line into a task.
    @discardableResult
    public static func createActionItemsFromNotes(of meeting: Meeting, in context: ModelContext) -> [TaskItem] {
        let existing = Set((meeting.actionItems ?? []).map { task in
            preserveActionItemOrigin(for: task)
            return task.sourceActionItemTitle ?? task.title
        })
        var seen = existing
        var created: [TaskItem] = []
        for title in actionItemTitles(inNotes: meeting.notes) where !seen.contains(title) {
            seen.insert(title)
            let task = addActionItem(title, to: meeting, in: context)
            task.sourceActionItemTitle = title
            created.append(task)
        }
        return created
    }
}
