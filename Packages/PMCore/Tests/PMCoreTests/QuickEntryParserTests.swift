import Foundation
import Testing
@testable import PMCore

/// Fixed clock: Friday 2026-12-04 10:00, Asia/Shanghai.
let testCalendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    c.locale = Locale(identifier: "zh_CN")
    c.firstWeekday = 2
    return c
}()

let testNow = date(2026, 12, 4, 10, 0)

func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
    testCalendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

struct QuickEntryParserTests {
    let parser = QuickEntryParser(calendar: testCalendar)

    func parse(_ s: String) -> QuickEntry { parser.parse(s, now: testNow) }

    @Test func meetingWithDayTimeProjectAndPriority() {
        let e = parse("明天下午3点 和张三对齐需求 #Alpha !高")
        #expect(e.kind == .meeting)
        #expect(e.title == "和张三对齐需求")
        #expect(e.date == date(2026, 12, 5, 15, 0))
        #expect(e.hasTime)
        #expect(e.projectName == "Alpha")
        #expect(e.priority == .high)
    }

    @Test func nextWeekday() {
        let e = parse("下周一 提交周报")
        #expect(e.kind == .task)
        #expect(e.title == "提交周报")
        #expect(e.date == date(2026, 12, 7))
        #expect(!e.hasTime)
    }

    @Test func plainWeekdayRollsForwardWhenPassed() {
        #expect(parse("周三 看设计稿").date == date(2026, 12, 9))
        #expect(parse("周六 整理书架").date == date(2026, 12, 5))
        #expect(parse("本周三 看设计稿").date == date(2026, 12, 2))
        #expect(parse("星期日 休息").date == date(2026, 12, 6))
    }

    @Test func absoluteDates() {
        #expect(parse("12月25日 发布 v1").date == date(2026, 12, 25))
        #expect(parse("12月25日 发布 v1").title == "发布 v1")
        #expect(parse("3月5号 年度规划").date == date(2027, 3, 5))
        #expect(parse("12/31 年终总结").date == date(2026, 12, 31))
        #expect(parse("20号 交房租").date == date(2026, 12, 20))
        #expect(parse("1号 交房租").date == date(2027, 1, 1))
    }

    @Test func impossibleDatesDoNotRollOver() {
        for input in ["2月30日 开会", "2/30 开会", "2027-02-29 开会", "32号 开会"] {
            let entry = parse(input)
            #expect(entry.invalidDate != nil)
            #expect(entry.date == nil)
            #expect(entry.title == "开会")
        }
        #expect(parse("2月29日 提交").date == date(2028, 2, 29))
        #expect(parse("2028-02-29 提交").date == date(2028, 2, 29))
        let february = parser.parse("31号 提交", now: date(2027, 2, 1))
        #expect(february.date == date(2027, 3, 31))
    }

    @Test func meetingTermsInsideTaskTitlesDoNotCreateMeetings() {
        #expect(parse("整理会议纪要").kind == .task)
        #expect(parse("准备客户评审材料").kind == .task)
        #expect(parse("Fix callback timeout").kind == .task)
        #expect(parse("Async rendering").kind == .task)
        #expect(parse("明天下午3点 和张三对齐需求").kind == .meeting)
        #expect(parse("Project sync").kind == .meeting)
    }

    @Test func times() {
        #expect(parse("3:30 写文档").date == date(2026, 12, 4, 15, 30))
        #expect(parse("上午10点 写文档").date == date(2026, 12, 4, 10, 0))
        #expect(parse("今晚8点半 复盘").date == date(2026, 12, 4, 20, 30))
        #expect(parse("今晚8点半 复盘").kind == .meeting)
        #expect(parse("后天上午十点 评审").date == date(2026, 12, 6, 10, 0))
        #expect(parse("中午12点 午饭").date == date(2026, 12, 4, 12, 0))
        #expect(parse("明天9点一刻 晨会").date == date(2026, 12, 5, 9, 15))
    }

    @Test func chineseNumeralWithoutContextIsNotATime() {
        let e = parse("看一点资料")
        #expect(e.date == nil)
        #expect(e.title == "看一点资料")
    }

    @Test func progressLog() {
        let e = parse("进展: 完成登录模块 #Alpha")
        #expect(e.kind == .progressLog)
        #expect(e.title == "完成登录模块")
        #expect(e.projectName == "Alpha")
    }

    @Test func plainTask() {
        let e = parse("买咖啡")
        #expect(e == QuickEntry(kind: .task, title: "买咖啡", date: nil, hasTime: false, projectName: nil, priority: nil))
    }

    @Test func bangPriority() {
        #expect(parse("修复崩溃 !!").priority == .high)
        #expect(parse("修复崩溃 !!").title == "修复崩溃")
        #expect(parse("整理文档 !低").priority == .low)
    }

    @Test func chineseNumbers() {
        #expect(QuickEntryParser.number("十") == 10)
        #expect(QuickEntryParser.number("十二") == 12)
        #expect(QuickEntryParser.number("二十五") == 25)
        #expect(QuickEntryParser.number("两") == 2)
        #expect(QuickEntryParser.number("7") == 7)
        #expect(QuickEntryParser.number("一二三") == nil)
    }
}
