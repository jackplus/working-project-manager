import Foundation
import PMCore
import SwiftData
import WidgetKit

/// The model container for whichever process is running shared code.
///
/// - App: the iCloud-synced container the UI uses (`AppContainer`), so intents run by Siri,
///   Shortcuts or a control update the UI immediately.
/// - Widget extension: the same App Group store without CloudKit. The app's mirroring
///   delegate exports those writes (from persistent history) the next time it runs.
@MainActor
enum SharedStore {
    #if WIDGET_EXTENSION
    private static var cached: ModelContainer?

    static func container() throws -> ModelContainer {
        if let cached { return cached }
        let container = try PMStore.makeContainer(.localOnly)
        cached = container
        return container
    }
    #else
    static func container() throws -> ModelContainer {
        try AppContainer.shared.get()
    }
    #endif

    static var context: ModelContext {
        get throws { try container().mainContext }
    }

    static func writeContext() throws -> ModelContext {
        ModelContext(try container())
    }

    static func task(id: UUID, in context: ModelContext) throws -> TaskItem? {
        var d = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return MeetingService.visibleTasks(try context.fetch(d)).first
    }

    static func project(id: UUID, in context: ModelContext) throws -> Project? {
        var d = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try context.fetch(d).first
    }

    /// Saves and asks every widget to redraw.
    static func save(_ context: ModelContext) throws {
        if context.hasChanges { try context.save() }
        WidgetRefresh.reloadAll()
    }
}

enum WidgetKind {
    static let now = "com.tedji.workingpm.now"
    static let today = "com.tedji.workingpm.today"
    static let quickAddControl = "com.tedji.workingpm.quickadd"
}

enum WidgetRefresh {
    static func reloadAll() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// `workingpm://` links opened from widgets.
enum DeepLink: Equatable {
    case today
    case quickCapture
    case meetings
    case task(UUID)

    static let scheme = "workingpm"

    var url: URL {
        switch self {
        case .today: URL(string: "workingpm://today")!
        case .quickCapture: URL(string: "workingpm://quickadd")!
        case .meetings: URL(string: "workingpm://meetings")!
        case let .task(id): URL(string: "workingpm://task/\(id.uuidString)")!
        }
    }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host() {
        case "today": self = .today
        case "quickadd": self = .quickCapture
        case "meetings": self = .meetings
        case "task":
            guard let id = UUID(uuidString: url.lastPathComponent) else { return nil }
            self = .task(id)
        default: return nil
        }
    }
}
