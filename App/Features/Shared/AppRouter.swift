import Observation
import PMCore
import SwiftUI

enum AppTab: Hashable {
    case today, week, projects, meetings, inbox, search
}

/// What the global "new item" sheet should create.
enum NewItem: Identifiable {
    case task(project: Project?, date: Date?)
    case meeting(project: Project?, date: Date?)
    case project

    var id: String {
        switch self {
        case .task: "task"
        case .meeting: "meeting"
        case .project: "project"
        }
    }
}

/// App-wide navigation state, shared by the tab view, toolbars and Mac menu commands.
@Observable
@MainActor
final class AppRouter {
    /// One router per process, so intents (Siri, controls) can drive the UI.
    static let shared = AppRouter()

    var tab: AppTab = .today
    var newItem: NewItem?
    /// iPhone: the quick-capture sheet. (The Mac uses a floating panel instead.)
    var showQuickCapture = false

    /// Opens the one-line quick capture: a sheet on iPhone, a floating panel on Mac.
    func presentQuickCapture() {
        #if os(macOS)
        QuickCapturePanel.shared.show()
        #else
        newItem = nil
        showQuickCapture = true
        #endif
    }

    /// Handles `workingpm://` links from widgets.
    func open(_ link: DeepLink) {
        switch link {
        case .today, .task: tab = .today
        case .meetings: tab = .meetings
        case .quickCapture: presentQuickCapture()
        }
    }
    #if DEBUG
    /// Set by `DebugLaunch` (`-debugScreen project|meeting|taskEditor|meetingEditor|projectEditor`).
    var debugScreen: DebugScreen?
    #endif
}

#if DEBUG
struct DebugScreen: Identifiable {
    let id: String
}
#endif

/// "+" toolbar menu used on every main screen.
struct AddMenu: View {
    @Environment(AppRouter.self) private var router
    var project: Project?
    var date: Date?

    var body: some View {
        Menu {
            Button("新建任务", systemImage: "checklist") {
                router.newItem = .task(project: project, date: date)
            }
            Button("新建会议", systemImage: "person.2") {
                router.newItem = .meeting(project: project, date: date)
            }
            if project == nil {
                Button("新建项目", systemImage: "folder.badge.plus") {
                    router.newItem = .project
                }
            }
        } label: {
            Label("新建", systemImage: "plus")
        }
    }
}

/// Navigation destinations shared by every tab's NavigationStack.
struct AppDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: Project.self) { ProjectDetailView(project: $0) }
            .navigationDestination(for: Meeting.self) { MeetingDetailView(meeting: $0) }
    }
}

extension View {
    func appDestinations() -> some View { modifier(AppDestinations()) }
}
