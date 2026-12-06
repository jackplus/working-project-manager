import PMCore
import SwiftData
import SwiftUI

/// Task row with completion toggle, tap-to-edit, swipe actions and a context menu.
struct TaskRow: View {
    @Environment(\.modelContext) private var context
    @Environment(\.currentTaskID) private var currentTaskID
    @Environment(\.dynamicTypeSize) private var typeSize
    let task: TaskItem
    var showProject = true
    @State private var editing = false

    private var isCurrent: Bool { task.id == currentTaskID }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: toggleDone) {
                Image(systemName: checkIcon)
                    .font(.title3)
                    .foregroundStyle(checkColor)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.isOpen ? "标记完成" : "标记未完成")

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .strikethrough(task.status == .done)
                    .foregroundStyle(task.isOpen ? .primary : .secondary)
                meta
            }
            Spacer(minLength: 0)
            if task.priority == .high && task.isOpen {
                Image(systemName: "flag.fill").font(.caption).foregroundStyle(.orange)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { editing = true }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(task.isOpen ? "完成" : "未完成", systemImage: task.isOpen ? "checkmark" : "arrow.uturn.backward",
                   action: toggleDone)
                .tint(.green)
        }
        .swipeActions(edge: .trailing) {
            Button("删除", systemImage: "trash", role: .destructive, action: deleteTask)
            if task.isOpen {
                Button("明天", systemImage: "arrow.right.circle") { schedule(daysFromToday: 1) }
                    .tint(.blue)
                currentButton.tint(.orange)
            }
        }
        .contextMenu { contextMenu }
        .sheet(isPresented: $editing) { TaskEditor(task: task) }
    }

    @ViewBuilder private var meta: some View {
        let items = metaItems
        if isCurrent || !items.isEmpty || (showProject && task.project != nil) {
            AdaptiveStack(spacing: 8) {
                if isCurrent {
                    Label("正在做", systemImage: "play.fill").foregroundStyle(Color.accentColor)
                }
                if showProject, let project = task.project { ProjectTag(project: project) }
                ForEach(items, id: \.text) { item in
                    Label(item.text, systemImage: item.icon).foregroundStyle(item.color)
                }
            }
            .font(.caption)
            .labelStyle(.titleAndIcon)
            .lineLimit(typeSize.metaLineLimit)
        }
    }

    private struct MetaItem { var text: String; var icon: String; var color: Color }

    private var metaItems: [MetaItem] {
        var items: [MetaItem] = []
        if let scheduled = task.scheduledDate(in: .current), task.isOpen {
            items.append(.init(text: Fmt.dayMaybeTime(scheduled), icon: "calendar", color: .secondary))
        }
        if let due = task.dueDate(in: .current), task.isOpen {
            let overdue = due < Calendar.current.startOfDay(for: .now)
            items.append(.init(text: "截止 \(Fmt.day(due))", icon: "flag", color: overdue ? .red : .secondary))
        }
        if let meeting = task.sourceMeeting {
            items.append(.init(text: meeting.title, icon: "person.2", color: .secondary))
        }
        if let done = task.completedAt, task.status == .done {
            items.append(.init(text: "\(Fmt.dayMaybeTime(done)) 完成", icon: "checkmark", color: .secondary))
        }
        return items
    }

    private var checkIcon: String {
        switch task.status {
        case .done: "checkmark.circle.fill"
        case .cancelled: "xmark.circle"
        case .doing: "circle.dotted.circle"
        case .todo: "circle"
        }
    }

    private var checkColor: Color {
        switch task.status {
        case .done: .green
        case .doing: .accentColor
        default: .secondary
        }
    }

    @ViewBuilder private var currentButton: some View {
        if isCurrent {
            Button("暂停", systemImage: "pause") { try? CurrentTaskService.pause(task, in: context) }
        } else {
            Button("开始做", systemImage: "play") { try? CurrentTaskService.start(task, in: context) }
        }
    }

    @ViewBuilder private var contextMenu: some View {
        Button("编辑", systemImage: "pencil") { editing = true }
        Button(task.isOpen ? "完成" : "标记未完成", systemImage: "checkmark", action: toggleDone)
        if task.isOpen {
            currentButton
            Menu("安排到", systemImage: "calendar") {
                ForEach(0..<7, id: \.self) { offset in
                    Button(dayLabel(offset)) { schedule(daysFromToday: offset) }
                }
                Divider()
                Button("清除计划日期") { task.schedule(on: nil) }
            }
        }
        ProjectChoiceMenu(current: task.project) { project in
            task.project = project
            if task.milestone?.project != project { task.milestone = nil }
            task.touch()
        }
        Divider()
        Button("删除", systemImage: "trash", role: .destructive, action: deleteTask)
    }

    private func dayLabel(_ offset: Int) -> String {
        Fmt.day(Calendar.current.date(byAdding: .day, value: offset, to: .now)!)
    }

    private func schedule(daysFromToday offset: Int) {
        let today = Calendar.current.startOfDay(for: .now)
        task.schedule(on: Calendar.current.date(byAdding: .day, value: offset, to: today))
    }

    private func toggleDone() {
        withAnimation {
            if task.isOpen {
                _ = try? CurrentTaskService.complete(task, in: context)
            } else {
                task.status = .todo
            }
        }
    }

    private func deleteTask() {
        try? CurrentTaskService.stopIfCurrent(task, in: context)
        MeetingService.deleteTask(task, in: context)
    }
}

struct MeetingRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let meeting: Meeting
    var showProject = true

    var body: some View {
        AdaptiveStack(alignment: .firstTextBaseline, spacing: 10) {
            if typeSize.isAccessibilitySize {
                Text("\(Fmt.time(meeting.startDate)) · \(meeting.durationMinutes)分")
                    .font(.callout.monospacedDigit().weight(.semibold))
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.time(meeting.startDate)).font(.callout.monospacedDigit().weight(.semibold))
                    Text("\(meeting.durationMinutes)分").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(minWidth: 44, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(meeting.title)
                    .strikethrough(meeting.status == .cancelled)
                AdaptiveStack(spacing: 8) {
                    if !Calendar.current.isDateInToday(meeting.startDate) {
                        Text(Fmt.day(meeting.startDate))
                    }
                    if !meeting.participants.isEmpty {
                        Label(meeting.participants, systemImage: "person")
                    }
                    if showProject, let project = meeting.project { ProjectTag(project: project) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(typeSize.metaLineLimit)
            }
            Spacer(minLength: 0)
            if meeting.status == .held {
                Image(systemName: "checkmark.seal").foregroundStyle(.green)
            }
        }
        .contextMenu {
            ProjectChoiceMenu(current: meeting.project) { MeetingService.setProject($0, for: meeting) }
        }
    }
}
