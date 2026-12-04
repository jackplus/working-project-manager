import PMCore
import SwiftData
import SwiftUI

extension EnvironmentValues {
    @Entry var currentTaskID: UUID?
}

/// Bottom tab bar on iPhone, sidebar on Mac — one code path via `.sidebarAdaptable`.
struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Query(PlanQueries.openTasks()) private var openTasks: [TaskItem]

    var body: some View {
        @Bindable var router = router
        let currentCandidates = CurrentTaskService.rankedCandidates(openTasks)
        let inboxCount = PlanQueries.inbox(openTasks: openTasks).count

        TabView(selection: $router.tab) {
            Tab("今日", systemImage: "sun.max", value: AppTab.today) {
                NavigationStack { TodayView().appDestinations() }
            }
            Tab("本周", systemImage: "calendar", value: AppTab.week) {
                NavigationStack { WeekView().appDestinations() }
            }
            Tab("项目", systemImage: "folder", value: AppTab.projects) {
                NavigationStack { ProjectListView().appDestinations() }
            }
            Tab("会议", systemImage: "person.2", value: AppTab.meetings) {
                NavigationStack { MeetingListView().appDestinations() }
            }
            Tab("收件箱", systemImage: "tray", value: AppTab.inbox) {
                NavigationStack { InboxView().appDestinations() }
            }
            .badge(inboxCount)
            #if os(macOS)
            // iPhone shows at most 5 tabs; there search lives in the Today toolbar instead.
            Tab(value: AppTab.search, role: .search) {
                NavigationStack { SearchView().appDestinations() }
            }
            #endif
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(\.currentTaskID, currentCandidates.first?.id)
        .onChange(of: currentCandidates.map(\.id), initial: true) {
            CurrentTaskService.reconcile(currentCandidates)
        }
        .sheet(item: $router.newItem) { item in
            switch item {
            case let .task(project, date): TaskEditor(project: project, date: date)
            case let .meeting(project, date): MeetingEditor(project: project, date: date)
            case .project: ProjectEditor()
            }
        }
        #if DEBUG
        .fullScreenCoverOrSheet(item: $router.debugScreen) { DebugScreenView(screen: $0) }
        #endif
    }
}

#if DEBUG
/// Renders one detail screen or editor directly, for screenshots without UI automation.
struct DebugScreenView: View {
    let screen: DebugScreen
    @Query(sort: \Project.createdAt) private var projects: [Project]
    @Query(sort: \Meeting.startDate) private var meetings: [Meeting]
    @Query(sort: \TaskItem.createdAt) private var tasks: [TaskItem]

    var body: some View {
        switch screen.id {
        case "project":
            if let p = projects.first { NavigationStack { ProjectDetailView(project: p).appDestinations() } }
        case "meeting":
            if let m = meetings.first { NavigationStack { MeetingDetailView(meeting: m).appDestinations() } }
        case "taskEditor":
            TaskEditor(task: tasks.first)
        case "meetingEditor":
            MeetingEditor(meeting: meetings.first)
        case "projectEditor":
            ProjectEditor(project: projects.first)
        case "settings":
            SettingsView()
        default:
            Text("Unknown debug screen \(screen.id)")
        }
    }
}

extension View {
    @ViewBuilder
    func fullScreenCoverOrSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        #if os(iOS)
        fullScreenCover(item: item, content: content)
        #else
        sheet(item: item, content: content)
        #endif
    }
}
#endif

#Preview {
    RootView()
        .environment(AppRouter())
        .environment(SyncMonitor(isEnabled: false))
        .modelContainer(SampleData.makePreviewContainer())
}
