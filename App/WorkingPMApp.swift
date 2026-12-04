import PMCore
import SwiftData
import SwiftUI

@main
struct WorkingPMApp: App {
    let container = AppContainer.make()
    @State private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                #if DEBUG
                .task { await DebugLaunch.apply(router: router, context: container.mainContext) }
                #endif
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1100, height: 720)
        #endif
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建任务") { router.newItem = .task(project: nil, date: nil) }
                    .keyboardShortcut("n")
                Button("新建会议") { router.newItem = .meeting(project: nil, date: nil) }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("新建项目") { router.newItem = .project }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandMenu("前往") {
                Button("今日") { router.tab = .today }.keyboardShortcut("1")
                Button("本周") { router.tab = .week }.keyboardShortcut("2")
                Button("项目") { router.tab = .projects }.keyboardShortcut("3")
                Button("会议") { router.tab = .meetings }.keyboardShortcut("4")
                Button("收件箱") { router.tab = .inbox }.keyboardShortcut("5")
                #if os(macOS)
                Button("搜索") { router.tab = .search }.keyboardShortcut("f")
                #endif
            }
        }
    }
}

enum AppContainer {
    /// Phase 3 switches this on once the iCloud container is verified on both devices.
    static let syncEnabled = false

    static func make() -> ModelContainer {
        do {
            return try PMStore.makeContainer(syncEnabled ? .cloudKit : .localOnly)
        } catch {
            // Note: a *missing* App Group entitlement is a SwiftData fatal error, not a thrown
            // error, so builds must always be signed (ad-hoc is fine for the simulator).
            print("⚠️ Shared store unavailable (\(error)); using default store")
            do {
                return try ModelContainer(for: PMStore.schema)
            } catch {
                fatalError("Could not create ModelContainer: \(error)")
            }
        }
    }
}

#if DEBUG
/// Debug-only launch arguments for screenshots / manual testing:
/// `-seedSampleData YES` fills an empty store, `-initialTab week|projects|meetings|inbox|search`.
@MainActor
enum DebugLaunch {
    static func apply(router: AppRouter, context: ModelContext) async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "seedSampleData"),
           (try? context.fetchCount(FetchDescriptor<Project>())) == 0 {
            SampleData.populate(context)
        }
        switch defaults.string(forKey: "initialTab") {
        case "week": router.tab = .week
        case "projects": router.tab = .projects
        case "meetings": router.tab = .meetings
        case "inbox": router.tab = .inbox
        case "search": router.tab = .search
        default: break
        }
        if let screen = defaults.string(forKey: "debugScreen") {
            // Presenting during the first frame is dropped; wait for the window.
            try? await Task.sleep(for: .milliseconds(600))
            router.debugScreen = DebugScreen(id: screen)
        }
    }
}
#endif
