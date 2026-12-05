import Foundation

public enum ProgressCalculator {
    /// Project progress in 0...1.
    ///
    /// - manual mode: `manualProgress`
    /// - automatic mode: done tasks / non-cancelled tasks; if there are no tasks,
    ///   done milestones / milestones; otherwise 1 for a finished project, else 0.
    public static func progress(for project: Project) -> Double {
        if project.progressMode == .manual {
            return clamp(project.manualProgress)
        }
        let tasks = MeetingService.visibleTasks(project.tasks ?? []).filter { $0.status != .cancelled }
        if !tasks.isEmpty {
            let done = tasks.filter { $0.status == .done }.count
            return Double(done) / Double(tasks.count)
        }
        let milestones = project.milestones ?? []
        if !milestones.isEmpty {
            let done = milestones.filter(\.isDone).count
            return Double(done) / Double(milestones.count)
        }
        return project.status == .done ? 1 : 0
    }

    /// Progress of a single milestone, based on its tasks.
    public static func progress(for milestone: Milestone) -> Double {
        if milestone.isDone { return 1 }
        let tasks = MeetingService.visibleTasks(milestone.tasks ?? []).filter { $0.status != .cancelled }
        guard !tasks.isEmpty else { return 0 }
        return Double(tasks.filter { $0.status == .done }.count) / Double(tasks.count)
    }

    static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}
