import Foundation
import SwiftData

/// Builds the shared `ModelContainer` used by the app and (later) its extensions.
public enum PMStore {
    public static let appGroupID = "group.com.tedji.workingpm"
    public static let cloudKitContainerID = "iCloud.com.tedji.workingpm"

    public static var modelTypes: [any PersistentModel.Type] { [
        Project.self, Milestone.self, TaskItem.self, Meeting.self, ProgressLog.self,
    ] }

    public static var schema: Schema { Schema(modelTypes) }

    public enum Mode: Sendable {
        /// App Group store mirrored to the CloudKit private database. Used by the main app.
        case cloudKit
        /// App Group store without sync. Used by extensions (the main app pushes changes)
        /// and during development before the CloudKit container is set up.
        case localOnly
        /// Ephemeral store for tests and previews.
        case inMemory
    }

    private enum StoreError: LocalizedError {
        case appGroupUnavailable

        var errorDescription: String? {
            "无法访问工作数据库所在的 App Group。请检查应用签名和 App Group 权限后重试。"
        }
    }

    public static func makeContainer(_ mode: Mode) throws -> ModelContainer {
        let configuration: ModelConfiguration
        if mode != .inMemory,
           FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) == nil {
            throw StoreError.appGroupUnavailable
        }
        switch mode {
        case .cloudKit:
            configuration = ModelConfiguration(
                "WorkingPM",
                schema: schema,
                groupContainer: .identifier(appGroupID),
                cloudKitDatabase: .private(cloudKitContainerID)
            )
        case .localOnly:
            configuration = ModelConfiguration(
                "WorkingPM",
                schema: schema,
                groupContainer: .identifier(appGroupID),
                cloudKitDatabase: .none
            )
        case .inMemory:
            configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
