import Foundation
import SwiftData

/// Keeps exactly one task marked as "what I'm doing right now".
public enum CurrentTaskService {

    public static func current(in context: ModelContext) throws -> TaskItem? {
        rankedCandidates(try context.fetch(PlanQueries.currentTasks())).first
    }

    /// A stable tie-breaker makes both devices choose the same task after an offline merge.
    public static func rankedCandidates(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.filter { $0.isCurrent && $0.isOpen }.sorted {
            let first = $0.currentStartedAt ?? $0.updatedAt
            let second = $1.currentStartedAt ?? $1.updatedAt
            return first == second ? $0.id.uuidString < $1.id.uuidString : first > second
        }
    }

    public static func reconcile(_ tasks: [TaskItem]) {
        for task in rankedCandidates(tasks).dropFirst() {
            clear(task)
        }
    }

    /// Makes `task` the current task and puts any previous current task back to todo.
    public static func start(_ task: TaskItem, in context: ModelContext) throws {
        let others = try context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.isCurrent == true }))
        for other in others where other.persistentModelID != task.persistentModelID {
            clear(other)
        }
        task.status = .doing
        task.isCurrent = true
        task.currentStartedAt = Date()
    }

    /// Stops working on `task` without finishing it.
    public static func pause(_ task: TaskItem, in context: ModelContext) throws {
        reconcile(try context.fetch(PlanQueries.currentTasks()))
        clear(task)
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
        reconcile(try context.fetch(PlanQueries.currentTasks()))
        task.status = .done
        task.completedAt = now
        let open = try context.fetch(PlanQueries.openTasks())
        let plan = PlanQueries.today(openTasks: open, now: now, calendar: calendar)
        return plan.overdue.first ?? plan.today.first
    }
}

public enum MeetingService {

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
