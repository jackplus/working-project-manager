import PMCore
import SwiftData
import SwiftUI

extension EnvironmentValues {
    @Entry var currentTaskID: UUID?
    @Entry var focusStoppedAt: Date?
}

/// Bottom tab bar on iPhone, sidebar on Mac — one code path via `.sidebarAdaptable`.
struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Query(PlanQueries.latestFocusStop()) private var focusStops: [FocusStop]
    @Query(PlanQueries.openTasks()) private var openTasks: [TaskItem]

    var body: some View {
        @Bindable var router = router
        let stoppedAt = focusStops.first?.date
        let current = CurrentTaskService.current(in: openTasks, stoppedAt: stoppedAt)
        let inboxCount = PlanQueries.inbox(openTasks: openTasks, stoppedAt: stoppedAt).count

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
        .environment(\.currentTaskID, current?.id)
        .environment(\.focusStoppedAt, stoppedAt)
        .sheet(item: $router.newItem) { item in
            switch item {
            case let .task(project, date): TaskEditor(project: project, date: date)
            case let .meeting(project, date): MeetingEditor(project: project, date: date)
            case .project: ProjectEditor()
            }
        }
        #if os(iOS)
        .sheet(isPresented: $router.showQuickCapture) { QuickCaptureSheet() }
        #endif
        .onOpenURL { url in
            if let link = DeepLink(url) { router.open(link) }
        }
        .onChange(of: scenePhase) {
            // Widgets read the same store; redraw them with whatever changed in the app.
            if scenePhase != .active { WidgetRefresh.reloadAll() }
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
        case "widgets":
            WidgetGallery()
        case "quickCapture":
            #if os(iOS)
            QuickCaptureSheet()
            #else
            QuickCaptureView().padding()
            #endif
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

import WidgetKit

/// Widget layouts at real sizes with live store data, for screenshots (`-debugScreen widgets`).
struct WidgetGallery: View {
    var body: some View {
        let entry = GlanceProvider.load()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    tile(NowWidgetView(entry: entry, familyOverride: .systemSmall), width: 170, height: 170)
                    #if os(iOS)
                    VStack(spacing: 12) {
                        lock(NowWidgetView(entry: entry, familyOverride: .accessoryRectangular), width: 170, height: 76)
                        lock(NowWidgetView(entry: entry, familyOverride: .accessoryCircular), width: 76, height: 76)
                    }
                    #endif
                }
                tile(NowWidgetView(entry: entry, familyOverride: .systemMedium), width: 364, height: 170)
                tile(TodayWidgetView(entry: entry, familyOverride: .systemMedium), width: 364, height: 170)
                tile(TodayWidgetView(entry: entry, familyOverride: .systemLarge), width: 364, height: 382)
            }
            .padding()
        }
        .background(Color.gray.opacity(0.25))
    }

    private func tile(_ view: some View, width: CGFloat, height: CGFloat) -> some View {
        view.padding(16)
            .frame(width: width, height: height)
            .background(.background, in: .rect(cornerRadius: 22))
    }

    private func lock(_ view: some View, width: CGFloat, height: CGFloat) -> some View {
        view.frame(width: width, height: height)
            .foregroundStyle(.white)
            .background(.black.opacity(0.55), in: .rect(cornerRadius: 12))
            .environment(\.colorScheme, .dark)
    }
}
#endif
