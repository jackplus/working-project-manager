import PMCore
import SwiftData
import SwiftUI

@main
struct WorkingPMApp: App {
    @State private var store = AppContainer.shared
    @State private var router = AppRouter.shared
    @State private var sync = SyncMonitor(isEnabled: AppContainer.syncEnabled)

    init() {
        #if os(macOS)
        GlobalHotKeys.register()
        #endif
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            switch store {
            case let .success(container):
                RootView()
                    .environment(router)
                    .environment(sync)
                    .modelContainer(container)
                #if DEBUG
                    .task { await DebugLaunch.apply(router: router, context: container.mainContext) }
                #endif
            case let .failure(error):
                ContentUnavailableView {
                    Label("无法打开工作数据库", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(error.localizedDescription)
                } actions: {
                    Button("重试") {
                        AppContainer.shared = Result { try AppContainer.make() }
                        store = AppContainer.shared
                    }
                }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 720)
        #endif
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .newItem) {
                Button("新建任务") { router.newItem = .task(project: nil, date: nil) }
                    .keyboardShortcut("n")
                Button("新建会议") { router.newItem = .meeting(project: nil, date: nil) }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("新建项目") { router.newItem = .project }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("快速记录…") { router.presentQuickCapture() }
                    .keyboardShortcut("k")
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

        #if os(macOS)
        Settings {
            if case let .success(container) = store {
                SettingsView()
                    .environment(sync)
                    .modelContainer(container)
            }
        }

        MenuBarExtra {
            if case let .success(container) = store {
                MenuBarPanel()
                    .environment(router)
                    .environment(sync)
                    .modelContainer(container)
            }
        } label: {
            Label("working PM", systemImage: "checkmark.circle")
        }
        .menuBarExtraStyle(.window)
        #endif
    }
}

enum AppContainer {
    /// iCloud sync (CloudKit private database). Debug builds can opt out with the launch
    /// argument `-disableCloudSync YES`, e.g. for screenshots with sample data.
    static let syncEnabled: Bool = {
        #if DEBUG
        return !UserDefaults.standard.bool(forKey: "disableCloudSync")
        #else
        return true
        #endif
    }()

    /// The one container for this process: the UI, intents run by Siri/Shortcuts and the Mac
    /// menu bar panel all share it, so their writes show up everywhere immediately.
    @MainActor static var shared: Result<ModelContainer, any Error> = Result { try make() }

    static func make() throws -> ModelContainer {
        #if DEBUG
        if syncEnabled, UserDefaults.standard.bool(forKey: "initCloudKitSchema") {
            do {
                try CloudKitSchemaInitializer.run()
                print("✅ CloudKit schema initialized in the development environment")
            } catch {
                print("❌ CloudKit schema initialization failed: \(error)")
            }
        }
        #endif
        return try PMStore.makeContainer(syncEnabled ? .cloudKit : .localOnly)
    }
}

#if DEBUG
/// Debug-only launch arguments for screenshots / manual testing:
/// `-seedSampleData YES` fills an empty store (only with `-disableCloudSync YES`, so sample data never
/// reaches iCloud), `-initialTab week|projects|meetings|inbox|search`,
/// `-initCloudKitSchema YES` pushes the schema to the CloudKit development environment.
@MainActor
enum DebugLaunch {
    static func apply(router: AppRouter, context: ModelContext) async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "seedSampleData"), !AppContainer.syncEnabled,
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
        if defaults.bool(forKey: "syncProbe") {
            await syncProbe(container: context.container)
        }
    }

    /// `-syncProbe YES`: prints what the local store contains every 5 s (to stderr), so sync can
    /// be verified from a terminal. A fresh context each tick picks up CloudKit imports.
    private static func syncProbe(container: ModelContainer) async {
        var last = ""
        while !Task.isCancelled {
            let context = ModelContext(container)
            var recent = FetchDescriptor<TaskItem>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
            recent.fetchLimit = 5
            let tasks = (try? context.fetch(recent)) ?? []
            let line = "[syncProbe] projects=\((try? context.fetchCount(FetchDescriptor<Project>())) ?? -1)"
                + " tasks=\((try? context.fetchCount(FetchDescriptor<TaskItem>())) ?? -1)"
                + " meetings=\((try? context.fetchCount(FetchDescriptor<Meeting>())) ?? -1)"
                + " recent=" + tasks.map { "\($0.title)[\($0.status.rawValue)\($0.isCurrent ? ",current" : "")]" }
                    .joined(separator: " | ")
            if line != last {
                FileHandle.standardError.write(Data("\(Date.now.formatted(date: .omitted, time: .standard)) \(line)\n".utf8))
                last = line
            }
            try? await Task.sleep(for: .seconds(5))
        }
    }
}
#endif
