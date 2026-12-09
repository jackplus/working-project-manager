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
        #expect(json.contains("\"version\" : 2"))
        let decoded = try BackupService.decode(data)
        #expect(decoded.tasks.map(\.id) == snapshot.tasks.map(\.id))
        #expect(decoded.projects.map(\.name) == snapshot.projects.map(\.name))
        #expect(decoded.exportedAt == testNow)
    }

    @Test func backupPreservesLocalDaysAndTaskOrigin() throws {
        let task = TaskItem(title: "整理合同")
        task.schedule(on: date(2026, 12, 5), calendar: testCalendar)
        task.setDueDay(date(2026, 12, 6), calendar: testCalendar)
        task.sourceActionItemTitle = "发合同"
        task.currentStartedAt = testNow
        task.sortIndex = 42
        context.insert(task)
        context.insert(FocusStop(date: testNow.addingTimeInterval(0.125)))
        try context.save()

        let snapshot = try BackupService.snapshot(in: context, now: testNow)
        let roundtrip = try BackupService.decode(BackupService.jsonData(snapshot))
        let record = try #require(roundtrip.tasks.first { $0.id == task.id })
        #expect(record.scheduledDay == 20261205 && record.dueDay == 20261206)
        #expect(record.sourceActionItemTitle == "发合同")
        #expect(record.currentStartedAt == testNow && record.sortIndex == 42)
        #expect(roundtrip.latestFocusStop == testNow.addingTimeInterval(0.125))
    }

    @Test func versionOneBackupStillDecodes() throws {
        let json = """
        {
            "version": 1, "exportedAt": "2026-12-04T02:00:00Z",
            "projects": [], "milestones": [], "meetings": [], "logs": [],
            "tasks": [{
                "id": "00000000-0000-0000-0000-000000000001", "title": "旧任务",
                "notes": "", "status": "todo", "priority": 1, "isCurrent": false,
                "createdAt": "2026-12-04T02:00:00Z", "updatedAt": "2026-12-04T02:00:00Z"
            }]
        }
        """
        let snapshot = try BackupService.decode(Data(json.utf8))
        #expect(snapshot.version == 1)
        #expect(snapshot.tasks.first?.title == "旧任务" && snapshot.tasks.first?.scheduledDay == nil)
        #expect(snapshot.latestFocusStop == nil)
    }

    @Test func markdownReport() throws {
        let scheduledLoose = TaskItem(title: "预约体检", priority: .high, scheduledDate: date(2026, 12, 5))
        context.insert(scheduledLoose)
        try context.save()

        let md = try BackupService.markdown(in: context, now: testNow, calendar: testCalendar)
        #expect(md.hasPrefix("# working PM 导出"))
        #expect(md.contains("### working PM（进行中 · 25%）"))
        #expect(md.contains("- [ ] MVP 可用"))
        #expect(md.contains("- [ ] 实现数据模型（正在做，高优先级"))
        #expect(md.contains("项目周会"))
        #expect(md.contains("## 无项目待办\n\n"))
        #expect(md.contains("- [ ] 预约体检（高优先级，"))
        #expect(md.contains("- [ ] 买显示器支架\n"))

        // Empty loose-tasks section renders placeholder.
        let emptyContainer = try PMStore.makeContainer(.inMemory)
        let emptyMD = try BackupService.markdown(in: emptyContainer.mainContext, now: testNow, calendar: testCalendar)
        #expect(emptyMD.contains("## 无项目待办\n\n（无）\n"))
    }
}
