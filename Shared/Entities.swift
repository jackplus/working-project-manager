import AppIntents
import Foundation
import PMCore
import SwiftData

/// A task as seen by Shortcuts, Siri and widgets.
struct TaskEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "任务")
    static let defaultQuery = TaskEntityQuery()

    var id: UUID
    var title: String
    var projectName: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: projectName.map { "\($0)" },
            image: .init(systemName: "checklist")
        )
    }

    init(id: UUID, title: String, projectName: String? = nil) {
        self.id = id
        self.title = title
        self.projectName = projectName
    }

    init(_ task: TaskItem) {
        self.init(id: task.id, title: task.title, projectName: task.project?.name)
    }
}

struct TaskEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [TaskEntity] {
        let context = try SharedStore.context
        return try identifiers.compactMap { try SharedStore.task(id: $0, in: context) }.map(TaskEntity.init)
    }

    /// Open tasks, the current one and today's first.
    @MainActor
    func suggestedEntities() async throws -> [TaskEntity] {
        let context = try SharedStore.context
        let open = try context.fetch(PlanQueries.openTasks())
        let stoppedAt = try CurrentTaskService.stoppedAt(in: context)
        let plan = PlanQueries.today(openTasks: open, stoppedAt: stoppedAt)
        let first = (plan.current.map { [$0] } ?? []) + plan.overdue + plan.today
        let firstIDs = Set(first.map(\.id))
        let rest = PlanQueries.sorted(open.filter { !firstIDs.contains($0.id) }, stoppedAt: stoppedAt)
        return (first + rest).prefix(30).map(TaskEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [TaskEntity] {
        let context = try SharedStore.context
        return MeetingService.visibleTasks(try context.fetch(PlanQueries.openTasks()))
            .filter { $0.title.localizedCaseInsensitiveContains(string) }
            .prefix(30).map(TaskEntity.init)
    }
}

/// A project as seen by Shortcuts and Siri.
struct ProjectEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "项目")
    static let defaultQuery = ProjectEntityQuery()

    var id: UUID
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "folder"))
    }

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    init(_ project: Project) {
        self.init(id: project.id, name: project.name)
    }
}

struct ProjectEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ProjectEntity] {
        let context = try SharedStore.context
        return try identifiers.compactMap { try SharedStore.project(id: $0, in: context) }.map(ProjectEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [ProjectEntity] {
        try SharedStore.context.fetch(PlanQueries.openProjects()).map(ProjectEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [ProjectEntity] {
        try SharedStore.context.fetch(FetchDescriptor<Project>())
            .filter { $0.name.localizedCaseInsensitiveContains(string) }
            .map(ProjectEntity.init)
    }
}
