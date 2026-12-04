import Foundation
import SwiftData

/// Demo content for SwiftUI previews and first-launch exploration.
public enum SampleData {

    @MainActor
    public static func makePreviewContainer() -> ModelContainer {
        let container = try! PMStore.makeContainer(.inMemory)
        populate(container.mainContext)
        return container
    }

    public static func populate(_ context: ModelContext, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int, hour: Int? = nil) -> Date {
            let d = calendar.date(byAdding: .day, value: offset, to: today)!
            guard let hour else { return d }
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d)!
        }

        let app = Project(name: "working PM", summary: "个人工作/项目管理工具（iPhone + Mac）",
                          priority: .high, colorHex: "#4F7DF3", icon: "checklist",
                          startDate: day(-3), targetDate: day(25))
        let site = Project(name: "官网改版", summary: "新版官网设计与上线",
                           colorHex: "#F59E0B", icon: "globe", targetDate: day(40))
        context.insert(app)
        context.insert(site)

        let m1 = Milestone(title: "MVP 可用", dueDate: day(10), project: app)
        let m2 = Milestone(title: "TestFlight 自用", dueDate: day(20), project: app)
        context.insert(m1)
        context.insert(m2)

        let tasks: [TaskItem] = [
            TaskItem(title: "搭建工程脚手架", priority: .high, scheduledDate: day(-1), project: app),
            TaskItem(title: "实现数据模型", priority: .high, scheduledDate: day(0), project: app),
            TaskItem(title: "今日视图 UI", scheduledDate: day(0), project: app),
            TaskItem(title: "本周视图 UI", scheduledDate: day(2), project: app),
            TaskItem(title: "确认首页视觉稿", priority: .high, dueDate: day(-1), project: site),
            TaskItem(title: "整理竞品官网", scheduledDate: day(1), project: site),
            TaskItem(title: "买显示器支架"),
        ]
        tasks.forEach(context.insert)
        tasks[0].status = .done
        tasks[0].milestone = m1
        tasks[1].milestone = m1
        tasks[1].status = .doing
        tasks[1].isCurrent = true

        let standup = Meeting(title: "和设计师对齐首页方案", startDate: day(0, hour: 15), durationMinutes: 45,
                              participants: "小王", location: "腾讯会议",
                              agenda: "1. 首屏信息结构\n2. 配色", project: site)
        let review = Meeting(title: "项目周会", startDate: day(3, hour: 10), durationMinutes: 60,
                             participants: "团队", agenda: "本周进展与风险")
        context.insert(standup)
        context.insert(review)

        context.insert(ProgressLog(content: "完成需求梳理和开发计划。", date: day(-1), project: app))
    }
}
