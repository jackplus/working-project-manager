import Foundation
import SwiftData
import Testing
@testable import PMCore

@MainActor
struct GlanceSnapshotTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try PMStore.makeContainer(.inMemory)
        SampleData.populate(container.mainContext, now: testNow, calendar: testCalendar)
        try container.mainContext.save()
    }

    @Test func currentTaskComesFirstThenOverdue() throws {
        let s = try GlanceSnapshot.make(in: context, now: testNow, calendar: testCalendar)
        #expect(s.current?.title == "实现数据模型")
        #expect(s.current?.isCurrent == true)
        #expect(s.current?.projectName == "working PM")
        #expect(s.suggestion == nil)
        #expect(s.todayTasks.first?.title == "实现数据模型")
        let overdue = try #require(s.todayTasks.first { $0.title == "确认首页视觉稿" })
        #expect(overdue.isOverdue)
        #expect(s.todayTasks.firstIndex { $0.title == "确认首页视觉稿" } == 1)
        #expect(!s.todayTasks.contains { $0.title == "买显示器支架" })
        #expect(s.remainingCount == s.todayTasks.count - 1)
    }

    @Test func nextMeetingAndRefreshTime() throws {
        let s = try GlanceSnapshot.make(in: context, now: testNow, calendar: testCalendar)
        let meeting = try #require(s.nextMeeting)
        #expect(meeting.title == "和设计师对齐首页方案")
        #expect(s.meetingsLeftToday == 1)
        // Refresh when the meeting starts.
        #expect(s.nextChange == meeting.start)

        let during = meeting.start.addingTimeInterval(10 * 60)
        let live = try GlanceSnapshot.make(in: context, now: during, calendar: testCalendar)
        #expect(live.nextMeeting?.isLive(at: during) == true)
        #expect(live.nextChange == meeting.end)

        let after = meeting.end.addingTimeInterval(60)
        let later = try GlanceSnapshot.make(in: context, now: after, calendar: testCalendar)
        #expect(later.nextMeeting?.title == "项目周会")
        #expect(later.meetingsLeftToday == 0)
        // Next meeting is days away: refresh at midnight instead.
        #expect(later.nextChange == testCalendar.date(byAdding: .day, value: 1,
                                                       to: testCalendar.startOfDay(for: after)))
    }

    @Test func suggestsNextTaskWhenNothingIsCurrent() throws {
        let current = try #require(try CurrentTaskService.current(in: context))
        try CurrentTaskService.pause(current, in: context)
        let s = try GlanceSnapshot.make(in: context, now: testNow, calendar: testCalendar)
        #expect(s.current == nil)
        #expect(s.suggestion?.title == "确认首页视觉稿")
    }
}
