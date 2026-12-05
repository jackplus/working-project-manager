#if os(macOS)
import AppKit
import PMCore
import SwiftData
import SwiftUI

/// Menu bar window: what I'm doing, the next meeting, today's to-dos and a capture field.
struct MenuBarPanel: View {
    @Environment(\.modelContext) private var context
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Query(PlanQueries.latestFocusStop()) private var focusStops: [FocusStop]
    @Query(PlanQueries.openTasks()) private var openTasks: [TaskItem]
    @Query(PlanQueries.plannedMeetings()) private var meetings: [Meeting]

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = timeline.date
            let plan = PlanQueries.today(openTasks: openTasks, now: now, stoppedAt: focusStops.first?.date)
            let next = PlanQueries.liveMeetings(meetings, now: now).first

            VStack(alignment: .leading, spacing: 14) {
                header(now: now)
                currentSection(plan: plan)
                if let next { meetingSection(next, now: now) }
                todaySection(plan: plan)
                QuickAddField(placeholder: "快速记录：明天10点 评审 #项目")
                    .padding(10)
                    .background(.background.secondary, in: .rect(cornerRadius: 10))
                Divider()
                footer
            }
            .padding(16)
            .frame(width: 340)
        }
    }

    // MARK: Sections

    private func header(now: Date) -> some View {
        HStack {
            Text("working PM").font(.headline)
            Spacer()
            Text(Fmt.weekdayHeader(now)).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func currentSection(plan: PlanQueries.TodayPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle(plan.current == nil ? "接下来" : "正在做", systemImage: "scope")
            if let task = plan.current {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title).font(.title3.weight(.semibold)).lineLimit(2)
                        if let project = task.project { ProjectTag(project: project) }
                    }
                    Spacer()
                    Button("暂停", systemImage: "pause.fill") { act { try CurrentTaskService.pause(task, in: context) } }
                        .labelStyle(.iconOnly)
                        .help("暂停")
                    Button("完成", systemImage: "checkmark") { act { try CurrentTaskService.complete(task, in: context) } }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderedProminent)
                        .help("完成")
                }
            } else if let task = plan.overdue.first ?? plan.today.first {
                HStack {
                    Text(task.title).lineLimit(2)
                    Spacer()
                    Button("开始", systemImage: "play.fill") { act { try CurrentTaskService.start(task, in: context) } }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Text("今天没有待办，享受一下 ☕️").foregroundStyle(.secondary)
            }
        }
    }

    private func meetingSection(_ meeting: Meeting, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("下一个会议", systemImage: "person.2")
            Text(meeting.title).font(.body.weight(.medium)).lineLimit(2)
            Text(Fmt.meetingWhen(start: meeting.startDate, end: meeting.endDate, now: now))
                .font(.callout)
                .foregroundStyle(meeting.startDate.timeIntervalSince(now) < 15 * 60 ? .orange : .secondary)
            if !meeting.participants.isEmpty {
                Text(meeting.participants).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func todaySection(plan: PlanQueries.TodayPlan) -> some View {
        let tasks = plan.overdue + plan.today
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("今日待办 \(tasks.count)", systemImage: "checklist")
                ForEach(tasks.prefix(5)) { task in
                    HStack(spacing: 8) {
                        Button {
                            act { try CurrentTaskService.complete(task, in: context) }
                        } label: {
                            Image(systemName: "circle").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("完成")
                        .accessibilityLabel("完成「\(task.title)」")
                        Text(task.title).lineLimit(1)
                            .foregroundStyle(plan.overdue.contains { $0.id == task.id } ? .red : .primary)
                        Spacer()
                        Button("开始", systemImage: "play") { act { try CurrentTaskService.start(task, in: context) } }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help("开始做")
                    }
                    .font(.callout)
                }
                if tasks.count > 5 {
                    Text("还有 \(tasks.count - 5) 项…").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("打开 working PM") { openMainWindow() }
            Spacer()
            Button("设置", systemImage: "gearshape") {
                NSApp.activate()
                openSettings()
            }
            .labelStyle(.iconOnly)
            Button("退出", systemImage: "power") { NSApp.terminate(nil) }
                .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
    }

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    // MARK: Actions

    private func act(_ change: () throws -> Void) {
        do {
            try change()
            try context.save()
        } catch {
            NSSound.beep()
        }
        WidgetRefresh.reloadAll()
    }

    private func openMainWindow() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}
#endif
