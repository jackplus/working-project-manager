#if DEBUG
import CoreData
import Foundation
import PMCore
import SwiftData

/// Pushes the full record schema (every field, including ones that are still nil everywhere)
/// to the CloudKit **development** environment. Run once after schema changes with the launch
/// argument `-initCloudKitSchema YES`, then deploy the schema to production in the CloudKit Console.
///
/// Uses a throwaway store so the real database is never touched.
enum CloudKitSchemaInitializer {
    enum Failure: LocalizedError {
        case modelUnavailable
        var errorDescription: String? { "无法从 SwiftData 模型生成 Core Data 模型" }
    }

    static func run() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "workingpm-schema-\(UUID().uuidString).store")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
            containerIdentifier: PMStore.cloudKitContainerID
        )
        description.shouldAddStoreAsynchronously = false

        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: PMStore.modelTypes) else {
            throw Failure.modelUnavailable
        }
        let container = NSPersistentCloudKitContainer(name: "WorkingPMSchema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]

        nonisolated(unsafe) var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }

        try container.initializeCloudKitSchema()

        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try coordinator.remove(store)
        }
        try? FileManager.default.removeItem(at: url)
    }
}
#endif
