import PMCore
import SwiftData
import SwiftUI

/// Tasks without a project and without a date: capture first, organize later.
struct InboxView: View {
    @Environment(\.focusStoppedAt) private var stoppedAt
    @Query(PlanQueries.openTasks()) private var openTasks: [TaskItem]

    var body: some View {
        let inbox = PlanQueries.inbox(openTasks: openTasks, stoppedAt: stoppedAt)
        List {
            Section {
                QuickAddField(placeholder: "记下任何事，稍后再整理")
            } footer: {
                Text("没有项目和日期的任务会留在这里。点开任务指定项目或日期，或右键/长按「安排到」某天。")
            }
            Section {
                if inbox.isEmpty {
                    ContentUnavailableView("收件箱已清空", systemImage: "tray",
                                           description: Text("所有任务都已分配项目或日期"))
                }
                ForEach(inbox) { TaskRow(task: $0) }
            }
        }
        .navigationTitle("收件箱")
        .toolbar { ToolbarItem { AddMenu() } }
    }
}
