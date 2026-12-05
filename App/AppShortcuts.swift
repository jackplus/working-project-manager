import AppIntents

/// Siri phrases and Spotlight / Shortcuts entries that work without any setup.
struct WorkingPMShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QuickCaptureIntent(),
            phrases: [
                "用\(.applicationName)记一下",
                "在\(.applicationName)快速记录",
                "\(.applicationName)记一下",
            ],
            shortTitle: "快速记录",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: CurrentStatusIntent(),
            phrases: [
                "\(.applicationName)现在在做什么",
                "\(.applicationName)下一个会议",
                "查看\(.applicationName)状态",
            ],
            shortTitle: "当前状态",
            systemImageName: "scope"
        )
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "在\(.applicationName)添加任务",
                "用\(.applicationName)新建任务",
            ],
            shortTitle: "添加任务",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: AddMeetingIntent(),
            phrases: [
                "在\(.applicationName)添加会议",
                "用\(.applicationName)约一个沟通",
            ],
            shortTitle: "添加会议",
            systemImageName: "person.2"
        )
        AppShortcut(
            intent: CompleteCurrentTaskIntent(),
            phrases: [
                "在\(.applicationName)完成当前任务",
                "\(.applicationName)完成正在做的任务",
            ],
            shortTitle: "完成当前任务",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: StartTaskIntent(),
            phrases: [
                "在\(.applicationName)开始做\(\.$task)",
                "用\(.applicationName)开始任务",
            ],
            shortTitle: "开始做任务",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: LogProgressIntent(),
            phrases: [
                "在\(.applicationName)记录\(\.$project)进展",
                "用\(.applicationName)记录项目进展",
            ],
            shortTitle: "记录进展",
            systemImageName: "chart.line.uptrend.xyaxis"
        )
        AppShortcut(
            intent: OpenQuickCaptureIntent(),
            phrases: ["打开\(.applicationName)快速记录"],
            shortTitle: "打开快速记录",
            systemImageName: "plus.circle"
        )
    }
}
