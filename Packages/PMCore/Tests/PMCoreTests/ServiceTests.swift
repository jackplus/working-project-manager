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
        #expect(PlanQueries.unfiled(openTasks: open).map(\.title) == ["inbox"])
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

    @Test func timelineBuckets() throws {
        // testNow is Friday 2026-12-04; the week starts Monday 11-30.
        let overdue = TaskItem(title: "overdue", dueDate: date(2026, 12, 3))
        let overdueRescheduled = TaskItem(title: "overdueRescheduled", scheduledDate: date(2026, 12, 5), dueDate: date(2026, 12, 3))
        let carried = TaskItem(title: "carried", scheduledDate: date(2026, 12, 1))
        let today = TaskItem(title: "today", scheduledDate: date(2026, 12, 4, 18))
        today.isCurrent = true
        today.status = .doing
        today.currentStartedAt = testNow
        let tomorrow = TaskItem(title: "tomorrow", scheduledDate: date(2026, 12, 5))
        let sunday = TaskItem(title: "sunday", dueDate: date(2026, 12, 6))
        let nextWeek = TaskItem(title: "nextWeek", scheduledDate: date(2026, 12, 9))
        let earlierDue = TaskItem(title: "earlierDue", scheduledDate: date(2026, 12, 20), dueDate: date(2026, 12, 10))
        let later = TaskItem(title: "later", scheduledDate: date(2026, 12, 14))
        let loose = TaskItem(title: "loose")
        let done = TaskItem(title: "done", scheduledDate: date(2026, 12, 4))
        done.status = .done

        let meeting = Meeting(title: "评审", startDate: testNow)
        context.insert(meeting)
        let dupA = MeetingService.addActionItem("发合同", to: meeting, in: context)
        dupA.sourceActionItemTitle = "发合同"
        let dupB = MeetingService.addActionItem("发合同", to: meeting, in: context)
        dupB.sourceActionItemTitle = "发合同"

        let all = [overdue, overdueRescheduled, carried, today, tomorrow, sunday, nextWeek, earlierDue, later, loose, done, dupA, dupB]
        all.forEach(context.insert)
        try context.save()

        let groups = PlanQueries.timeline(openTasks: all, now: testNow, calendar: testCalendar)
        let byBucket = Dictionary(uniqueKeysWithValues: groups.map { ($0.bucket, $0.tasks.map(\.title)) })
        #expect(groups.map(\.bucket) == [.overdue, .today, .tomorrow, .thisWeek, .nextWeek, .later, .unscheduled])
        #expect(byBucket[.overdue] == ["overdue", "overdueRescheduled"])
        #expect(byBucket[.today] == ["today", "carried"])
        #expect(byBucket[.tomorrow] == ["tomorrow"])
        #expect(byBucket[.thisWeek] == ["sunday"])
        #expect(byBucket[.nextWeek] == ["nextWeek", "earlierDue"])
        #expect(byBucket[.later] == ["later"])
        #expect(byBucket[.unscheduled] == ["loose", "发合同"])

        // When focus is stopped after `today` started, it no longer sorts ahead of carried by current-task privilege.
        carried.priority = .high
        let afterStop = PlanQueries.timeline(
            openTasks: all,
            now: testNow,
            calendar: testCalendar,
            stoppedAt: testNow.addingTimeInterval(60)
        )
        let todayAfterStop = Dictionary(uniqueKeysWithValues: afterStop.map { ($0.bucket, $0.tasks.map(\.title)) })[.today]
        #expect(todayAfterStop == ["carried", "today"])
    }

    @Test func timelineOnSundayPutsMondayInTomorrow() throws {
        let monday = TaskItem(title: "monday", scheduledDate: date(2026, 12, 7))
        let tuesday = TaskItem(title: "tuesday", scheduledDate: date(2026, 12, 8))
        [monday, tuesday].forEach(context.insert)
        let groups = PlanQueries.timeline(openTasks: [monday, tuesday], now: date(2026, 12, 6, 12), calendar: testCalendar)
        #expect(groups.map(\.bucket) == [.tomorrow, .nextWeek])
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

    @Test func pastMeetingsDoNotCrowdOutTheNextMeeting() throws {
        for minute in 0..<25 {
            context.insert(Meeting(title: "old", startDate: date(2026, 12, 4, 8, minute), durationMinutes: 15))
        }
        let next = Meeting(title: "next", startDate: date(2026, 12, 4, 11))
        context.insert(next)
        try context.save()
        let meetings = try context.fetch(PlanQueries.plannedMeetings())
        #expect(PlanQueries.liveMeetings(meetings, now: testNow).map(\.id) == [next.id])
    }

    @Test func taskDaysSurviveTimeZoneChanges() throws {
        var losAngeles = testCalendar
        losAngeles.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let day = date(2026, 12, 5)
        let task = TaskItem(title: "交报告")
        task.schedule(on: day, calendar: testCalendar)
        task.setDueDay(day, calendar: testCalendar)
        context.insert(task)
        try context.save()

        let fridayEvening = date(2026, 12, 5, 8)
        let monday = PlanQueries.startOfWeek(containing: fridayEvening, calendar: losAngeles)
        let days = PlanQueries.weekDays(containing: monday, calendar: losAngeles)
        let week = PlanQueries.week(days: days, tasks: [task], meetings: [], calendar: losAngeles)
        #expect(week[5].tasks.map(\.id) == [task.id])
        #expect(losAngeles.component(.day, from: try #require(task.dueDate(in: losAngeles))) == 5)
        #expect(PlanQueries.today(openTasks: [task], now: fridayEvening, calendar: losAngeles).today.isEmpty)
        let saturdayInLosAngeles = date(2026, 12, 5, 20)
        let today = PlanQueries.today(openTasks: [task], now: saturdayInLosAngeles, calendar: losAngeles)
        #expect(today.today.map(\.id) == [task.id])
        #expect(today.overdue.isEmpty)

        task.schedule(on: day, hasTime: true, calendar: testCalendar)
        #expect(task.scheduledDate(in: losAngeles) == day)
        task.schedule(on: nil, calendar: testCalendar)
        task.setDueDay(nil, calendar: testCalendar)
        #expect(task.planDate(in: losAngeles) == nil)
    }

    @Test func mondayWeekBoundaryIgnoresSystemFirstWeekday() {
        var calendar = testCalendar
        calendar.firstWeekday = 1
        let sunday = date(2026, 12, 6)
        let monday = date(2026, 12, 7)
        #expect(calendar.isDate(sunday, equalTo: monday, toGranularity: .weekOfYear))
        #expect(PlanQueries.startOfWeek(containing: sunday, calendar: calendar) == date(2026, 11, 30))
        #expect(PlanQueries.startOfWeek(containing: monday, calendar: calendar) == monday)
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

    @Test func mergedCurrentTasksHaveOneWinnerAndKeepOtherTasksVisible() throws {
        let winner = TaskItem(title: "Mac")
        let scheduled = TaskItem(title: "iPhone", scheduledDate: testNow)
        let inbox = TaskItem(title: "offline")
        winner.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
        scheduled.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))
        let tasks = [scheduled, inbox, winner]
        for task in tasks {
            context.insert(task)
            task.status = .doing
            task.isCurrent = true
            task.currentStartedAt = task === inbox ? testNow.addingTimeInterval(-60) : testNow
        }
        scheduled.updatedAt = testNow.addingTimeInterval(60)
        try context.save()

        #expect(try CurrentTaskService.current(in: context)?.id == winner.id)
        let day = PlanQueries.today(openTasks: tasks, now: testNow, calendar: testCalendar)
        #expect(day.current?.id == winner.id)
        #expect(day.today.map(\.id) == [scheduled.id])
        #expect(PlanQueries.unfiled(openTasks: tasks).map(\.id) == [inbox.id])
        try CurrentTaskService.pause(winner, in: context)
        #expect(try CurrentTaskService.current(in: context) == nil)
        #expect(tasks.allSatisfy { $0.status == .todo && !$0.isCurrent })
    }

    @Test func lateStartCannotUndoAStopEvenAfterDeletingTheStoppedTask() throws {
        let stopped = TaskItem(title: "Mac")
        context.insert(stopped)
        try CurrentTaskService.start(stopped, in: context, now: testNow)
        let pauseTime = testNow.addingTimeInterval(60)
        try CurrentTaskService.pause(stopped, in: context, now: pauseTime)
        context.delete(stopped)
        try context.save()

        let offline = TaskItem(title: "iPhone")
        offline.status = .doing
        offline.isCurrent = true
        offline.currentStartedAt = testNow.addingTimeInterval(-60)
        context.insert(offline)
        try context.save()
        let reloaded = ModelContext(container)
        let stop = try CurrentTaskService.stoppedAt(in: reloaded)
        #expect(stop == pauseTime)
        #expect(try CurrentTaskService.current(in: reloaded) == nil)
        let tasks = try reloaded.fetch(PlanQueries.openTasks())
        #expect(PlanQueries.unfiled(openTasks: tasks, stoppedAt: stop).map(\.id) == [offline.id])
        #expect(try GlanceSnapshot.make(in: reloaded, now: pauseTime).current == nil)

        let saved = try #require(tasks.first)
        try CurrentTaskService.start(saved, in: reloaded, now: pauseTime)
        #expect(try CurrentTaskService.current(in: reloaded)?.id == offline.id)
    }

    @Test func completingClosedTasksPreservesStatusAndCompletionDate() throws {
        let task = TaskItem(title: "任务")
        context.insert(task)
        try CurrentTaskService.start(task, in: context, now: testNow.addingTimeInterval(-60))
        try CurrentTaskService.complete(task, in: context, now: testNow, calendar: testCalendar)
        #expect(try CurrentTaskService.stoppedAt(in: context) == testNow)
        try CurrentTaskService.complete(task, in: context, now: testNow.addingTimeInterval(3600))
        #expect(task.completedAt == testNow)
        task.status = .cancelled
        try CurrentTaskService.complete(task, in: context, now: testNow.addingTimeInterval(7200))
        #expect(task.status == .cancelled && task.completedAt == nil)
    }

    @Test func staleEditorAppliesOnlyChangedFields() throws {
        struct Fields {
            var title: String
            var status: TaskStatus
            var notes: String
        }
        let task = TaskItem(title: "原始标题", notes: "旧备注")
        context.insert(task)
        let original = Fields(title: task.title, status: task.status, notes: task.notes)
        var draft = original
        draft.title = "更新标题"
        task.notes = "另一端更新的备注"
        task.status = .done
        let completion = task.completedAt
        var changes = EditChanges(task, original: original, draft: draft)
        changes.apply(\.title, to: \.title)
        changes.apply(\.status, to: \.status)
        changes.apply(\.notes, to: \.notes)
        #expect(changes.hasChanges)
        #expect(task.title == "更新标题")
        #expect(task.notes == "另一端更新的备注")
        #expect(task.status == .done && task.completedAt == completion)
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
        created[0].title = "周五前出两版配色"
        created[0].status = .done
        try context.save()
        #expect(MeetingService.createActionItemsFromNotes(of: m, in: context).isEmpty)
        #expect(m.actionItems?.count == 3)
    }

    @Test func movingMeetingCarriesItsOpenActionItems() throws {
        let old = Project(name: "旧")
        let new = Project(name: "新")
        let other = Project(name: "别处")
        let mOld = Milestone(title: "旧里程碑", project: old)
        let mOther = Milestone(title: "别处里程碑", project: other)
        let meeting = Meeting(title: "评审", startDate: testNow, project: old)
        [old, new, other].forEach(context.insert)
        [mOld, mOther].forEach(context.insert)
        context.insert(meeting)
        let follows = MeetingService.addActionItem("跟进", to: meeting, in: context)
        follows.milestone = mOld
        let loose = MeetingService.addActionItem("无项目", to: meeting, in: context)
        loose.project = nil
        let elsewhere = MeetingService.addActionItem("别处的", to: meeting, in: context)
        elsewhere.project = other
        elsewhere.milestone = mOther
        let finished = MeetingService.addActionItem("已完成", to: meeting, in: context)
        finished.milestone = mOld
        finished.status = .done

        let past = testNow.addingTimeInterval(-3600)
        meeting.updatedAt = past
        [follows, loose, elsewhere, finished].forEach { $0.updatedAt = past }
        try context.save()

        MeetingService.setProject(new, for: meeting)
        #expect(meeting.project === new && meeting.updatedAt > past)
        #expect(follows.project === new && follows.milestone == nil && follows.updatedAt > past)
        #expect(loose.project === new && loose.updatedAt > past)
        #expect(elsewhere.project === other && elsewhere.milestone === mOther && elsewhere.updatedAt == past)
        #expect(finished.project === old && finished.milestone === mOld && finished.updatedAt == past)

        // Setting the same project is a no-op and does not absorb newly unfiled items or touch timestamps.
        let unfiledAfterMove = MeetingService.addActionItem("后加无项目", to: meeting, in: context)
        unfiledAfterMove.project = nil
        meeting.updatedAt = past
        unfiledAfterMove.updatedAt = past
        MeetingService.setProject(new, for: meeting)
        #expect(unfiledAfterMove.project == nil && unfiledAfterMove.updatedAt == past && meeting.updatedAt == past)

        // Moving to nil detaches open items in `new`, then linking nil -> old carries loose items along.
        MeetingService.setProject(nil, for: meeting)
        #expect(meeting.project == nil && follows.project == nil)
        MeetingService.setProject(old, for: meeting)
        #expect(meeting.project === old && follows.project === old && elsewhere.project === other)
    }

    @Test func relinkingActionItemMeetingDoesNotResurrectOfflineDuplicate() throws {
        let m1 = Meeting(title: "评审1", startDate: testNow)
        let m2 = Meeting(title: "评审2", startDate: testNow.addingTimeInterval(3600))
        context.insert(m1)
        context.insert(m2)
        m1.notes = "- [ ] 发合同"
        let first = try #require(MeetingService.createActionItemsFromNotes(of: m1, in: context).first)
        let duplicate = MeetingService.addActionItem("发合同", to: m1, in: context)
        duplicate.sourceActionItemTitle = "发合同"
        try context.save()

        let visible = MeetingService.visibleActionItem(for: first)
        MeetingService.setMeeting(m2, for: visible, in: context)
        try context.save()

        let remaining = try context.fetch(FetchDescriptor<TaskItem>())
        #expect(remaining.count == 1)
        #expect(remaining.first?.id == visible.id)
        #expect(remaining.first?.sourceMeeting === m2)
        #expect(remaining.first?.sourceActionItemTitle == nil)
    }

    @Test func offlineActionItemCopiesCoalesceWithoutDroppingDivergentEdits() throws {
        let project = Project(name: "项目")
        let meeting = Meeting(title: "评审", startDate: testNow, project: project)
        context.insert(project)
        context.insert(meeting)
        meeting.notes = "- [ ] 发合同"
        let first = try #require(MeetingService.createActionItemsFromNotes(of: meeting, in: context).first)
        let imported = MeetingService.addActionItem("发合同", to: meeting, in: context)
        imported.sourceActionItemTitle = "发合同"
        try context.save()
        let items = try #require(meeting.actionItems)
        #expect(MeetingService.visibleTasks(items).count == 1)
        #expect(MeetingService.createActionItemsFromNotes(of: meeting, in: context).isEmpty)

        first.status = .done
        #expect(MeetingService.visibleTasks(items).map(\.id) == [first.id])
        #expect(project.progress == 1)
        imported.notes = "已与法务确认草案"
        #expect(Set(MeetingService.visibleTasks(items).map(\.id)) == Set([first.id, imported.id]))
        #expect(project.progress == 0.5)

        imported.notes = ""
        MeetingService.deleteTask(first, in: context)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<TaskItem>()) == 0)
    }

    @Test func failedQuickCaptureRollsBackBeforeRetry() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = PMStore.schema
        let url = folder.appending(path: "capture.store")
        let writable = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let writer = try ModelContainer(for: schema, configurations: [writable])
        writer.mainContext.insert(TaskItem(title: "已有任务"))
        try writer.mainContext.save()

        let readOnly = ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
        let reader = try ModelContainer(for: schema, configurations: [readOnly])
        let failedContext = ModelContext(reader)
        let entry = QuickEntryParser(calendar: testCalendar).parse("发报告", now: testNow)
        #expect(throws: (any Error).self) { try QuickEntryService.save(entry, in: failedContext) }
        #expect(!failedContext.hasChanges)
        let beforeRetry = try ModelContext(writer).fetch(FetchDescriptor<TaskItem>())
        #expect(beforeRetry.map(\.title) == ["已有任务"])

        _ = try QuickEntryService.save(entry, in: ModelContext(writer))
        let records = try ModelContext(writer).fetch(FetchDescriptor<TaskItem>())
        #expect(records.filter { $0.title == "发报告" }.count == 1)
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

        let invalid = parser.parse("2月30日 开会", now: testNow)
        #expect(throws: QuickEntryError.invalidDate("2月30日")) {
            try QuickEntryService.commit(invalid, in: context, now: testNow, calendar: testCalendar)
        }
        var corrected = invalid
        corrected.invalidDate = nil
        corrected.date = date(2026, 12, 5)
        #expect(QuickEntryService.meetingStart(for: corrected, now: testNow, calendar: testCalendar) == date(2026, 12, 5, 10))
        corrected.kind = .task
        corrected.title = "准备会议资料"
        guard case .task(let correctedTask) = try QuickEntryService.commit(
            corrected, in: context, now: testNow, calendar: testCalendar
        ) else { Issue.record("expected corrected task"); return }
        #expect(correctedTask.title == "准备会议资料")
        #expect(correctedTask.scheduledDate(in: testCalendar) == date(2026, 12, 5))
    }

    @Test func sampleDataPopulates() throws {
        SampleData.populate(context, now: testNow, calendar: testCalendar)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Project>()) == 2)
        #expect(try CurrentTaskService.current(in: context)?.title == "实现数据模型")
    }
}
