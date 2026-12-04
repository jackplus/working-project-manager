import Foundation
import SwiftData
import Testing
@testable import PMCore

@MainActor
struct ServiceTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try PMStore.makeContainer(.inMemory)
    }

    // MARK: Progress

    @Test func automaticProgressFromTasks() throws {
        let p = Project(name: "A")
        context.insert(p)
        let tasks = (0..<4).map { TaskItem(title: "t\($0)", project: p) }
        tasks.forEach(context.insert)
        tasks[0].status = .done
        tasks[1].status = .done
        tasks[2].status = .cancelled
        try context.save()
        #expect(abs(p.progress - 2.0 / 3.0) < 0.0001)
    }

    @Test func progressFallsBackToMilestonesThenStatus() throws {
        let p = Project(name: "A")
        context.insert(p)
        #expect(p.progress == 0)
        p.status = .done
        #expect(p.progress == 1)
        p.status = .active
        let m1 = Milestone(title: "m1", project: p)
        let m2 = Milestone(title: "m2", project: p)
        context.insert(m1); context.insert(m2)
        m1.isDone = true
        try context.save()
        #expect(p.progress == 0.5)
    }

    @Test func manualProgressIsClamped() {
        let p = Project(name: "A")
        context.insert(p)
        p.progressMode = .manual
        p.manualProgress = 1.7
        #expect(p.progress == 1)
    }

    // MARK: Today / week

    @Test func todayBuckets() throws {
        let overdue = TaskItem(title: "overdue", dueDate: date(2026, 12, 3))
        let carried = TaskItem(title: "carried", scheduledDate: date(2026, 12, 2))
        let today = TaskItem(title: "today", priority: .high, scheduledDate: date(2026, 12, 4))
        let dueToday = TaskItem(title: "dueToday", dueDate: date(2026, 12, 4, 18))
        let tomorrow = TaskItem(title: "tomorrow", scheduledDate: date(2026, 12, 5))
        let inbox = TaskItem(title: "inbox")
        let current = TaskItem(title: "current")
        current.isCurrent = true
        current.status = .doing
        let all = [overdue, carried, today, dueToday, tomorrow, inbox, current]
        all.forEach(context.insert)
        try context.save()

        let open = try context.fetch(PlanQueries.openTasks())
        let plan = PlanQueries.today(openTasks: open, now: testNow, calendar: testCalendar)
        #expect(plan.current?.title == "current")
        #expect(plan.overdue.map(\.title) == ["overdue"])
        #expect(plan.today.map(\.title) == ["today", "carried", "dueToday"])
        #expect(PlanQueries.inbox(openTasks: open).map(\.title) == ["inbox"])
    }

    @Test func weekGrouping() throws {
        let days = PlanQueries.weekDays(containing: testNow, calendar: testCalendar)
        #expect(days.first == date(2026, 11, 30))
        #expect(days.count == 7)

        let t = TaskItem(title: "wed", scheduledDate: date(2026, 12, 2, 9))
        let m = Meeting(title: "fri meeting", startDate: date(2026, 12, 4, 15))
        let cancelled = Meeting(title: "cancelled", startDate: date(2026, 12, 4, 16))
        cancelled.status = .cancelled
        [t].forEach(context.insert)
        [m, cancelled].forEach(context.insert)

        let week = PlanQueries.week(days: days, tasks: [t], meetings: [m, cancelled], calendar: testCalendar)
        #expect(week[2].tasks.map(\.title) == ["wed"])
        #expect(week[4].meetings.map(\.title) == ["fri meeting"])
    }

    @Test func nextMeetingSkipsEndedAndCancelled() throws {
        let ended = Meeting(title: "ended", startDate: date(2026, 12, 4, 8), durationMinutes: 30)
        let ongoing = Meeting(title: "ongoing", startDate: date(2026, 12, 4, 9, 45), durationMinutes: 60)
        let later = Meeting(title: "later", startDate: date(2026, 12, 5, 9))
        [ended, ongoing, later].forEach(context.insert)
        try context.save()
        #expect(try PlanQueries.nextMeeting(in: context, now: testNow)?.title == "ongoing")
        ongoing.status = .held
        #expect(try PlanQueries.nextMeeting(in: context, now: testNow)?.title == "later")
    }

    // MARK: Current task

    @Test func onlyOneCurrentTask() throws {
        let a = TaskItem(title: "a", scheduledDate: date(2026, 12, 4))
        let b = TaskItem(title: "b", scheduledDate: date(2026, 12, 4))
        context.insert(a); context.insert(b)
        try CurrentTaskService.start(a, in: context)
        try CurrentTaskService.start(b, in: context)
        #expect(!a.isCurrent && a.status == .todo)
        #expect(b.isCurrent && b.status == .doing)
        #expect(try CurrentTaskService.current(in: context)?.title == "b")

        let next = try CurrentTaskService.complete(b, in: context, now: testNow, calendar: testCalendar)
        #expect(b.status == .done && !b.isCurrent && b.completedAt == testNow)
        #expect(next?.title == "a")
    }

    // MARK: Meetings

    @Test func actionItemsFromNotes() throws {
        let p = Project(name: "A")
        let m = Meeting(title: "sync", startDate: testNow, project: p)
        context.insert(p); context.insert(m)
        m.notes = """
        讨论了首页方案
        - [ ] 出两版配色
        - [x] 已完成的事
        TODO: 约法务评审
        行动项：更新排期
        """
        #expect(MeetingService.actionItemTitles(inNotes: m.notes) == ["出两版配色", "约法务评审", "更新排期"])
        let created = MeetingService.createActionItemsFromNotes(of: m, in: context)
        #expect(created.count == 3)
        #expect(created.allSatisfy { $0.project === p && $0.sourceMeeting === m })
        try context.save()
        // Running again does not duplicate.
        #expect(MeetingService.createActionItemsFromNotes(of: m, in: context).isEmpty)
    }

    // MARK: Quick entry commit

    @Test func commitQuickEntries() throws {
        let p = Project(name: "Alpha 项目")
        context.insert(p)
        let parser = QuickEntryParser(calendar: testCalendar)

        guard case .meeting(let meeting) = try QuickEntryService.commit(
            parser.parse("明天下午3点 和张三对齐 #alpha", now: testNow), in: context, now: testNow, calendar: testCalendar
        ) else { Issue.record("expected meeting"); return }
        #expect(meeting.project === p)
        #expect(meeting.startDate == date(2026, 12, 5, 15))

        guard case .task(let task) = try QuickEntryService.commit(
            parser.parse("写周报 #不存在", now: testNow), in: context, now: testNow, calendar: testCalendar
        ) else { Issue.record("expected task"); return }
        #expect(task.project == nil)
        #expect(task.title == "写周报 #不存在")

        guard case .meeting(let undated) = try QuickEntryService.commit(
            parser.parse("周会", now: testNow), in: context, now: testNow, calendar: testCalendar
        ) else { Issue.record("expected meeting"); return }
        #expect(undated.startDate == date(2026, 12, 4, 11))

        #expect(throws: QuickEntryError.projectRequired) {
            try QuickEntryService.commit(parser.parse("进展: 做完了", now: testNow), in: context)
        }
        guard case .progressLog(let log) = try QuickEntryService.commit(
            parser.parse("进展: 完成数据模型 #Alpha", now: testNow), in: context, now: testNow
        ) else { Issue.record("expected log"); return }
        #expect(log.project === p)

        guard case .task(let inProject) = try QuickEntryService.commit(
            parser.parse("补充单元测试", now: testNow), in: context, defaultProject: p, now: testNow
        ) else { Issue.record("expected task"); return }
        #expect(inProject.project === p)
    }

    @Test func sampleDataPopulates() throws {
        SampleData.populate(context, now: testNow, calendar: testCalendar)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Project>()) == 2)
        #expect(try CurrentTaskService.current(in: context)?.title == "实现数据模型")
    }
}
