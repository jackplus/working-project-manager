import PMCore
import SwiftData
import SwiftUI

struct SearchView: View {
    @Query(sort: \TaskItem.updatedAt, order: .reverse) private var tasks: [TaskItem]
    @Query(sort: \Meeting.startDate, order: .reverse) private var meetings: [Meeting]
    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @State private var query = ""

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let projectHits = q.isEmpty ? [] : projects.filter { match($0.name, $0.summary) }
        let meetingHits = q.isEmpty ? [] : meetings.filter {
            match($0.title, $0.participants, $0.agenda, $0.notes)
        }
        let taskHits = q.isEmpty ? [] : MeetingService.visibleTasks(tasks).filter { match($0.title, $0.notes) }

        List {
            if !projectHits.isEmpty {
                Section("项目") {
                    ForEach(projectHits) { p in NavigationLink(value: p) { ProjectRow(project: p) } }
                }
            }
            if !meetingHits.isEmpty {
                Section("会议") {
                    ForEach(meetingHits) { m in NavigationLink(value: m) { MeetingRow(meeting: m) } }
                }
            }
            if !taskHits.isEmpty {
                Section("任务") { ForEach(taskHits) { TaskRow(task: $0) } }
            }
        }
        .overlay {
            if q.isEmpty {
                ContentUnavailableView("搜索", systemImage: "magnifyingglass",
                                       description: Text("搜索任务、会议纪要、参与人和项目"))
            } else if projectHits.isEmpty && meetingHits.isEmpty && taskHits.isEmpty {
                ContentUnavailableView.search(text: q)
            }
        }
        .navigationTitle("搜索")
        .searchable(text: $query, prompt: "任务、会议、项目")
    }

    private func match(_ fields: String...) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return fields.contains { $0.localizedStandardContains(q) }
    }
}
