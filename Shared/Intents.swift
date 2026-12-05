import AppIntents
import Foundation
import PMCore
import SwiftData

// Intents shared by the app (Siri, Shortcuts, Spotlight, Action button) and the widget
// extension (interactive widget buttons, controls). `perform()` runs on the main actor
// against `SharedStore`, then saves and reloads widgets.

struct IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

enum PriorityOption: String, AppEnum {
    case low, medium, high

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "优先级")
    static let caseDisplayRepresentations: [PriorityOption: DisplayRepresentation] = [
        .low: "低", .medium: "中", .high: "高",
    ]

    var priority: Priority {
        switch self {
        case .low: .low
        case .medium: .medium
        case .high: .high
        }
    }
}

// MARK: - Capture

/// One sentence in, the same parser as the in-app quick-add field.
struct QuickCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "快速记录"
    static let description = IntentDescription(
        "用一句话记录任务、会议或项目进展，例如「明天下午3点 和张三沟通 #官网 !高」或「进展: 完成登录 #官网」。"
    )

    @Parameter(title: "内容", requestValueDialog: "要记录什么？")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("记录 \(\.$text)") }

    init() {}
    init(text: String) { self.text = text }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.writeContext()
        let entry = QuickEntryParser().parse(text)
        let result: QuickEntryResult
        do {
            result = try QuickEntryService.save(entry, in: context)
        } catch QuickEntryError.emptyTitle {
            throw IntentFailure(message: "内容是空的")
        } catch QuickEntryError.projectRequired {
            throw IntentFailure(message: "记录进展需要指定项目，例如：进展: 完成登录 #项目名")
        } catch let QuickEntryError.invalidDate(value) {
            throw IntentFailure(message: "无法识别的日期：\(value)")
        }
        WidgetRefresh.reloadAll()
        switch result {
        case let .task(task):
            let when = task.planDate.map { "（\(Fmt.dayMaybeTime($0))）" } ?? ""
            return .result(dialog: "已添加任务「\(task.title)」\(when)")
        case let .meeting(meeting):
            return .result(dialog: "已添加会议「\(meeting.title)」，\(Fmt.dayTime(meeting.startDate))")
        case let .progressLog(log):
            return .result(dialog: "已记录「\(log.project?.name ?? "")」的进展")
        }
    }
}

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "添加任务"
    static let description = IntentDescription("新建一个任务，可指定计划日期、项目和优先级。")

    @Parameter(title: "标题", requestValueDialog: "任务是什么？")
    var title: String

    @Parameter(title: "计划日期")
    var date: Date?

    @Parameter(title: "项目")
    var project: ProjectEntity?

    @Parameter(title: "优先级", default: .medium)
    var priority: PriorityOption

    static var parameterSummary: some ParameterSummary {
        Summary("添加任务 \(\.$title)") {
            \.$date
            \.$project
            \.$priority
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<TaskEntity> {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentFailure(message: "任务标题是空的") }
        let context = try SharedStore.writeContext()
        let owner = try project.flatMap { try SharedStore.project(id: $0.id, in: context) }
        let task = TaskItem(title: trimmed, priority: priority.priority, project: owner)
        task.schedule(on: date)
        context.insert(task)
        try SharedStore.save(context)
        let when = date.map { "（\(Fmt.day($0))）" } ?? ""
        return .result(value: TaskEntity(task), dialog: "已添加任务「\(trimmed)」\(when)")
    }
}

struct AddMeetingIntent: AppIntent {
    static let title: LocalizedStringResource = "添加会议"
    static let description = IntentDescription("记录下一次会议或沟通：时间、对象和所属项目。")

    @Parameter(title: "主题", requestValueDialog: "和谁沟通什么？")
    var title: String

    @Parameter(title: "开始时间", requestValueDialog: "什么时候？")
    var start: Date

    @Parameter(title: "时长（分钟）", default: 30, inclusiveRange: (5, 480))
    var duration: Int

    @Parameter(title: "参与人")
    var participants: String?

    @Parameter(title: "项目")
    var project: ProjectEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("在 \(\.$start) 开会：\(\.$title)") {
            \.$duration
            \.$participants
            \.$project
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentFailure(message: "会议主题是空的") }
        let context = try SharedStore.writeContext()
        let owner = try project.flatMap { try SharedStore.project(id: $0.id, in: context) }
        let meeting = Meeting(title: trimmed, startDate: start, durationMinutes: duration,
                              participants: participants ?? "", project: owner)
        context.insert(meeting)
        try SharedStore.save(context)
        return .result(dialog: "已添加会议「\(trimmed)」，\(Fmt.dayTime(start))")
    }
}

struct LogProgressIntent: AppIntent {
    static let title: LocalizedStringResource = "记录项目进展"
    static let description = IntentDescription("给项目追加一条进展日志。")

    @Parameter(title: "项目", requestValueDialog: "哪个项目？")
    var project: ProjectEntity

    @Parameter(title: "进展", requestValueDialog: "有什么进展？")
    var content: String

    static var parameterSummary: some ParameterSummary { Summary("给 \(\.$project) 记录进展 \(\.$content)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw IntentFailure(message: "进展内容是空的") }
        let context = try SharedStore.writeContext()
        guard let owner = try SharedStore.project(id: project.id, in: context) else {
            throw IntentFailure(message: "找不到这个项目")
        }
        context.insert(ProgressLog(content: text, project: owner))
        owner.touch()
        try SharedStore.save(context)
        return .result(dialog: "已记录「\(owner.name)」的进展")
    }
}

// MARK: - Current task

struct StartTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "开始做任务"
    static let description = IntentDescription("把任务设为「正在做」，之前正在做的任务回到待办。")

    @Parameter(title: "任务", requestValueDialog: "开始做哪个任务？")
    var task: TaskEntity

    static var parameterSummary: some ParameterSummary { Summary("开始做 \(\.$task)") }

    init() {}
    init(task: TaskEntity) { self.task = task }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.writeContext()
        guard let item = try SharedStore.task(id: task.id, in: context), item.isOpen else {
            throw IntentFailure(message: "这个任务已完成或不存在")
        }
        try CurrentTaskService.start(item, in: context)
        try SharedStore.save(context)
        return .result(dialog: "开始做「\(item.title)」")
    }
}

struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "完成任务"
    static let description = IntentDescription("把任务标记为已完成。")

    @Parameter(title: "任务", requestValueDialog: "完成哪个任务？")
    var task: TaskEntity

    static var parameterSummary: some ParameterSummary { Summary("完成 \(\.$task)") }

    init() {}
    init(task: TaskEntity) { self.task = task }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.writeContext()
        guard let item = try SharedStore.task(id: task.id, in: context) else {
            WidgetRefresh.reloadAll()
            throw IntentFailure(message: "找不到这个任务")
        }
        guard item.status != .cancelled else {
            WidgetRefresh.reloadAll()
            return .result(dialog: "「\(item.title)」已取消")
        }
        guard item.isOpen else {
            WidgetRefresh.reloadAll()
            return .result(dialog: "「\(item.title)」已完成")
        }
        let next = try CurrentTaskService.complete(item, in: context)
        try SharedStore.save(context)
        let hint = next.map { "。下一个：「\($0.title)」" } ?? ""
        return .result(dialog: "已完成「\(item.title)」\(hint)")
    }
}

struct CompleteCurrentTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "完成当前任务"
    static let description = IntentDescription("把「正在做」的任务标记为已完成。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.writeContext()
        guard let current = try CurrentTaskService.current(in: context) else {
            return .result(dialog: "现在没有正在做的任务")
        }
        let next = try CurrentTaskService.complete(current, in: context)
        try SharedStore.save(context)
        let hint = next.map { "。下一个：「\($0.title)」" } ?? ""
        return .result(dialog: "已完成「\(current.title)」\(hint)")
    }
}

struct PauseCurrentTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "暂停当前任务"
    static let description = IntentDescription("停止「正在做」的任务，它会回到待办。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try SharedStore.writeContext()
        guard let current = try CurrentTaskService.current(in: context) else {
            return .result(dialog: "现在没有正在做的任务")
        }
        try CurrentTaskService.pause(current, in: context)
        try SharedStore.save(context)
        return .result(dialog: "已暂停「\(current.title)」")
    }
}

// MARK: - Status

/// "What am I doing, and what's next?" — answered by Siri without opening the app.
struct CurrentStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "查看当前状态"
    static let description = IntentDescription("正在做的任务、下一个会议和今天剩余的任务数。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = try GlanceSnapshot.make(in: SharedStore.context)
        var parts: [String] = []
        if let current = s.current {
            parts.append("正在做「\(current.title)」")
        } else if let suggestion = s.suggestion {
            parts.append("现在没有正在做的任务，建议先做「\(suggestion.title)」")
        } else {
            parts.append("现在没有正在做的任务")
        }
        if let m = s.nextMeeting {
            parts.append(m.isLive(at: s.date)
                ? "会议「\(m.title)」进行中，还剩 \(Fmt.minutes(m.end.timeIntervalSince(s.date)))"
                : "下一个会议「\(m.title)」，\(Fmt.meetingWhen(start: m.start, end: m.end, now: s.date))")
        }
        parts.append(s.remainingCount == 0 ? "今天的任务都清空了" : "今天还有 \(s.remainingCount) 项任务")
        return .result(dialog: "\(parts.joined(separator: "；"))。")
    }
}

// MARK: - Open the app

/// Opens the app straight into quick capture (Control Center, Action button, widgets).
struct OpenQuickCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "打开快速记录"
    static let description = IntentDescription("打开 working PM 并直接进入快速记录输入框。")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        AppRouter.shared.presentQuickCapture()
        #endif
        return .result()
    }
}
