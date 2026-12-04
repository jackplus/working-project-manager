import Foundation
import SwiftData

/// Keeps exactly one task marked as "what I'm doing right now".
public enum CurrentTaskService {

    public static func current(in context: ModelContext) throws -> TaskItem? {
        try context.fetch(PlanQueries.currentTask()).first
    }

    /// Makes `task` the current task and puts any previous current task back to todo.
    public static func start(_ task: TaskItem, in context: ModelContext) throws {
        let others = try context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.isCurrent == true }))
        for other in others where other.persistentModelID != task.persistentModelID {
            other.isCurrent = false
            if other.status == .doing { other.status = .todo }
        }
        task.status = .doing
        task.isCurrent = true
        task.touch()
    }

    /// Stops working on `task` without finishing it.
    public static func pause(_ task: TaskItem) {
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

    /// Turns checklist items in the meeting notes into tasks, skipping titles that already exist
    /// as action items of this meeting. Returns the newly created tasks.
    @discardableResult
    public static func createActionItemsFromNotes(of meeting: Meeting, in context: ModelContext) -> [TaskItem] {
        let existing = Set((meeting.actionItems ?? []).map(\.title))
        var seen = existing
        var created: [TaskItem] = []
        for title in actionItemTitles(inNotes: meeting.notes) where !seen.contains(title) {
            seen.insert(title)
            created.append(addActionItem(title, to: meeting, in: context))
        }
        return created
    }
}
