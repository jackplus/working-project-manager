import PMCore
import SwiftData
import SwiftUI

/// Every open task in one place, grouped by when it is due or by project.
/// Tasks don't need a project; ones without a date sit under "未安排".
struct TaskListView: View {
    enum Grouping: String, CaseIterable, Identifiable {
        case time, project
        var id: Self { self }
        var title: String { self == .time ? "按时间" : "按项目" }
    }

    enum ProjectFilter: Hashable {
        case all, none, project(UUID)
    }

    @Environment(\.focusStoppedAt) private var stoppedAt
    @Environment(AppRouter.self) private var router
    @Query(PlanQueries.openTasks()) private var openTasks: [TaskItem]
    @Query(PlanQueries.completedTasks()) private var completedTasks: [TaskItem]
    @Query(PlanQueries.openProjects()) private var projects: [Project]
    @AppStorage("tasks.grouping") private var grouping: Grouping = .time
    @State private var filter: ProjectFilter = .all
    @State private var showDone = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: .now)
        }
    }

    private func content(now: Date) -> some View {
        let tasks = MeetingService.visibleTasks(openTasks).filter(matchesFilter)
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now))!
        let recentlyDone = MeetingService.visibleTasks(completedTasks)
            .filter { ($0.completedAt ?? .distantPast) >= weekAgo && matchesFilter($0) }

        return List {
            switch grouping {
            case .time: timeSections(tasks, now: now)
            case .project: projectSections(tasks)
            }

            if !recentlyDone.isEmpty {
                Section {
                    if showDone {
                        ForEach(recentlyDone) { TaskRow(task: $0, showProject: filter == .all) }
                    }
                } header: {
                    Button {
                        withAnimation { showDone.toggle() }
                    } label: {
                        Label("近 7 天已完成 \(recentlyDone.count)", systemImage: showDone ? "chevron.down" : "chevron.right")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .overlay {
            if tasks.isEmpty && recentlyDone.isEmpty {
                ContentUnavailableView {
                    Label(filter == .all ? "没有待办任务" : "这里没有任务", systemImage: "checklist")
                } description: {
                    Text("在「今日」顶部快速添加，或点右上角「+」新建任务。项目是可选的。")
                } actions: {
                    Button("新建任务") { router.newItem = .task(project: filteredProject, date: nil) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem { viewMenu }
            ToolbarItem { AddMenu(project: filteredProject) }
        }
        .onChange(of: projects.map(\.id)) {
            if case let .project(id) = filter, !projects.contains(where: { $0.id == id }) {
                filter = .all
            }
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func timeSections(_ tasks: [TaskItem], now: Date) -> some View {
        let groups = PlanQueries.timeline(openTasks: tasks, now: now, stoppedAt: stoppedAt)
        ForEach(groups) { group in
            Section {
                ForEach(group.tasks) { TaskRow(task: $0, showProject: filter == .all) }
            } header: {
                HStack {
                    Text(group.bucket.title)
                    Text("\(group.tasks.count)").foregroundStyle(.secondary)
                }
                .foregroundStyle(group.bucket == .overdue ? .red : .primary)
            } footer: {
                if group.bucket == .unscheduled {
                    Text("没有日期的任务。右键或长按任务选择「安排到」某天。")
                }
            }
        }
    }

    @ViewBuilder
    private func projectSections(_ tasks: [TaskItem]) -> some View {
        let sorted = PlanQueries.sorted(tasks, stoppedAt: stoppedAt)
        let byProject = Dictionary(grouping: sorted) { $0.project?.id }
        // Open projects in their usual order, then closed projects that still have open tasks.
        let extra = sorted.compactMap(\.project).filter { p in !projects.contains { $0.id == p.id } }
        let ordered = (projects + extra).reduce(into: [Project]()) { list, p in
            if byProject[p.id] != nil, !list.contains(where: { $0.id == p.id }) { list.append(p) }
        }
        ForEach(ordered) { project in
            Section {
                ForEach(byProject[project.id] ?? []) { TaskRow(task: $0, showProject: false) }
            } header: {
                NavigationLink(value: project) {
                    HStack {
                        ProjectTag(project: project)
                        Text("\(byProject[project.id]?.count ?? 0)").foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        if let loose = byProject[nil], !loose.isEmpty {
            Section {
                ForEach(loose) { TaskRow(task: $0, showProject: false) }
            } header: {
                HStack {
                    Text("无项目")
                    Text("\(loose.count)").foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Filter

    private var viewMenu: some View {
        Menu {
            Picker("分组", selection: $grouping) {
                ForEach(Grouping.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("项目", selection: $filter) {
                Text("全部任务").tag(ProjectFilter.all)
                Text("无项目").tag(ProjectFilter.none)
                ForEach(projects) { Text($0.name).tag(ProjectFilter.project($0.id)) }
            }
            .pickerStyle(.menu)
        } label: {
            Label("显示", systemImage: filter == .all
                  ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
    }

    private var filteredProject: Project? {
        if case let .project(id) = filter { projects.first { $0.id == id } } else { nil }
    }

    private var title: String {
        switch filter {
        case .all: "任务"
        case .none: "任务 · 无项目"
        case .project: "任务 · \(filteredProject?.name ?? "")"
        }
    }

    private func matchesFilter(_ task: TaskItem) -> Bool {
        switch filter {
        case .all: true
        case .none: task.project == nil
        case let .project(id): task.project?.id == id
        }
    }
}
