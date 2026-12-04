import Foundation
import SwiftData
import Testing
@testable import PMCore

@MainActor
struct BackupTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try PMStore.makeContainer(.inMemory)
        SampleData.populate(container.mainContext, now: testNow, calendar: testCalendar)
        try container.mainContext.save()
    }

    @Test func snapshotKeepsRecordsAndRelationships() throws {
        let snapshot = try BackupService.snapshot(in: context, now: testNow)
        #expect(snapshot.projects.count == 2)
        #expect(snapshot.milestones.count == 2)
        #expect(snapshot.tasks.count == 7)
        #expect(snapshot.meetings.count == 2)
        #expect(snapshot.logs.count == 1)

        let app = try #require(snapshot.projects.first { $0.name == "working PM" })
        let modelTask = try #require(snapshot.tasks.first { $0.title == "实现数据模型" })
        #expect(modelTask.projectID == app.id)
        #expect(modelTask.milestoneID != nil)
        #expect(modelTask.isCurrent)
        #expect(snapshot.tasks.first { $0.title == "买显示器支架" }?.projectID == nil)
    }

    @Test func jsonRoundTrips() throws {
        let snapshot = try BackupService.snapshot(in: context, now: testNow)
        let data = try BackupService.jsonData(snapshot)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"version\" : 1"))
        let decoded = try BackupService.decode(data)
        // ISO 8601 drops sub-second precision, so compare structure rather than exact dates.
        #expect(decoded.tasks.map(\.id) == snapshot.tasks.map(\.id))
        #expect(decoded.projects.map(\.name) == snapshot.projects.map(\.name))
        #expect(decoded.exportedAt == testNow)
    }

    @Test func markdownReport() throws {
        let md = try BackupService.markdown(in: context, now: testNow, calendar: testCalendar)
        #expect(md.hasPrefix("# working PM 导出"))
        #expect(md.contains("### working PM（进行中 · 25%）"))
        #expect(md.contains("- [ ] MVP 可用"))
        #expect(md.contains("- [ ] 实现数据模型（正在做，高优先级"))
        #expect(md.contains("项目周会"))
        #expect(md.contains("## 收件箱\n\n- [ ] 买显示器支架"))
    }
}
