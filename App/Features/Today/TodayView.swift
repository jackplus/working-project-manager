import PMCore
import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Query(PlanQueries.openTasks()) private var openTasks: [TaskItem]
    @Query(PlanQueries.upcomingMeetings(limit: 20)) private var meetings: [Meeting]
    @Query private var doneToday: [TaskItem]
    @State private var showDone = false

    init() {
        _doneToday = Query(PlanQueries.tasksCompleted(since: Calendar.current.startOfDay(for: .now)))
    }

    var body: some View {
        let plan = PlanQueries.today(openTasks: openTasks)
        let live = meetings.filter { $0.endDate > .now }
        let todayMeetings = live.filter { Calendar.current.isDateInToday($0.startDate) }
        let nextMeeting = live.first

        List {
            Section {
                QuickAddField(defaultDate: Calendar.current.startOfDay(for: .now))
            }

            Section("正在做") {
                if let current = plan.current {
                    CurrentTaskCard(task: current)
                } else {
                    EmptyRow(text: "还没有进行中的任务。在任务上左滑或右键选择「开始做」。")
                }
            }

            if let nextMeeting, !Calendar.current.isDateInToday(nextMeeting.startDate) {
                Section("下一次会议") {
                    NavigationLink(value: nextMeeting) { MeetingRow(meeting: nextMeeting) }
                }
            }
            if !todayMeetings.isEmpty {
                Section("今日会议") {
                    ForEach(todayMeetings) { meeting in
                        NavigationLink(value: meeting) { MeetingRow(meeting: meeting) }
                    }
                }
            }

            if !plan.overdue.isEmpty {
                Section {
                    ForEach(plan.overdue) { TaskRow(task: $0) }
                } header: {
                    Label("已逾期 \(plan.overdue.count)", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }

            Section("今日计划") {
                if plan.today.isEmpty {
                    EmptyRow(text: "今天没有安排")
                } else {
                    ForEach(plan.today) { TaskRow(task: $0) }
                }
            }

            if !doneToday.isEmpty {
                Section {
                    if showDone {
                        ForEach(doneToday) { TaskRow(task: $0) }
                    }
                } header: {
                    Button {
                        withAnimation { showDone.toggle() }
                    } label: {
                        Label("今日已完成 \(doneToday.count)", systemImage: showDone ? "chevron.down" : "chevron.right")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("今日")
        .toolbar {
            #if DEBUG
            ToolbarItem {
                Button("示例数据", systemImage: "wand.and.stars") { SampleData.populate(context) }
            }
            #endif
            #if os(iOS)
            ToolbarItem {
                NavigationLink { SearchView() } label: {
                    Label("搜索", systemImage: "magnifyingglass")
                }
            }
            #endif
            ToolbarItem { AddMenu(date: Calendar.current.startOfDay(for: .now)) }
        }
    }
}

/// Prominent card for the single task being worked on.
struct CurrentTaskCard: View {
    @Environment(\.modelContext) private var context
    let task: TaskItem
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "play.circle.fill").foregroundStyle(Color.accentColor)
                Text(task.title).font(.title3.weight(.semibold))
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture { editing = true }
            HStack(spacing: 10) {
                if let project = task.project { ProjectTag(project: project) }
                if let due = task.dueDate {
                    Label("截止 \(Fmt.day(due))", systemImage: "flag").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("完成", systemImage: "checkmark") {
                    withAnimation { _ = try? CurrentTaskService.complete(task, in: context) }
                }
                .buttonStyle(.borderedProminent)
                Button("暂停", systemImage: "pause") {
                    withAnimation { CurrentTaskService.pause(task) }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $editing) { TaskEditor(task: task) }
    }
}

#Preview {
    NavigationStack { TodayView().appDestinations() }
        .environment(AppRouter())
        .modelContainer(SampleData.makePreviewContainer())
}
