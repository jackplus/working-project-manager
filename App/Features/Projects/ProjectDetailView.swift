import PMCore
import SwiftData
import SwiftUI

struct ProjectDetailView: View {
    @Environment(\.focusStoppedAt) private var stoppedAt
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @Bindable var project: Project

    @State private var editing = false
    @State private var newMilestone = ""
    @State private var newLog = ""
    @State private var showDoneTasks = false

    var body: some View {
        let tasks = MeetingService.visibleTasks(project.tasks ?? [])
        let openTasks = PlanQueries.sorted(tasks.filter(\.isOpen), stoppedAt: stoppedAt)
        let doneTasks = tasks.filter { !$0.isOpen }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        let milestones = (project.milestones ?? [])
            .sorted { ($0.dueDate ?? .distantFuture, $0.sortIndex) < ($1.dueDate ?? .distantFuture, $1.sortIndex) }
        let meetings = (project.meetings ?? []).sorted { $0.startDate > $1.startDate }
        let logs = (project.logs ?? []).sorted { $0.date > $1.date }

        List {
            overview

            Section("里程碑") {
                ForEach(milestones) { MilestoneRow(milestone: $0) }
                    .onDelete { offsets in offsets.map { milestones[$0] }.forEach(context.delete) }
                HStack {
                    Image(systemName: "plus").foregroundStyle(.secondary)
                    TextField("添加里程碑", text: $newMilestone)
                        .textFieldStyle(.plain)
                        .onSubmit(addMilestone)
                }
            }

            Section {
                if openTasks.isEmpty && doneTasks.isEmpty { EmptyRow(text: "暂无任务") }
                ForEach(openTasks) { TaskRow(task: $0, showProject: false) }
                if !doneTasks.isEmpty {
                    DisclosureGroup("已完成 \(doneTasks.count)", isExpanded: $showDoneTasks) {
                        ForEach(doneTasks) { TaskRow(task: $0, showProject: false) }
                    }
                }
            } header: {
                HStack {
                    Text("任务 · \(openTasks.count) 个待办")
                    Spacer()
                    Button("新建任务", systemImage: "plus") {
                        router.newItem = .task(project: project, date: nil)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }

            Section {
                if meetings.isEmpty { EmptyRow(text: "暂无会议") }
                ForEach(meetings) { meeting in
                    NavigationLink(value: meeting) { MeetingRow(meeting: meeting, showProject: false) }
                }
            } header: {
                HStack {
                    Text("会议")
                    Spacer()
                    Button("新建会议", systemImage: "plus") {
                        router.newItem = .meeting(project: project, date: nil)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }

            Section("进展日志") {
                VStack(alignment: .trailing, spacing: 6) {
                    TextField("记录今天的进展…", text: $newLog, axis: .vertical)
                        .lineLimit(2...6)
                        .textFieldStyle(.plain)
                    Button("记录", action: addLog)
                        .buttonStyle(.bordered)
                        .disabled(newLog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(logs) { LogRow(log: $0) }
                    .onDelete { offsets in offsets.map { logs[$0] }.forEach(context.delete) }
            }
        }
        .navigationTitle(project.name)
        .toolbar {
            ToolbarItem { AddMenu(project: project) }
            ToolbarItem { Button("编辑", systemImage: "pencil") { editing = true } }
        }
        .sheet(isPresented: $editing) {
            ProjectEditor(project: project, onDelete: { dismiss() })
        }
    }

    private var overview: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                ProjectIcon(project: project, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    if !project.summary.isEmpty {
                        Text(project.summary).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        Menu {
                            Picker("状态", selection: $project.status) {
                                ForEach(ProjectStatus.allCases) { Text($0.title).tag($0) }
                            }
                        } label: {
                            Label(project.status.title, systemImage: "circle.fill")
                                .labelStyle(.titleAndIcon)
                                .font(.caption)
                        }
                        .fixedSize()
                        if let start = project.startDate {
                            Label(Fmt.short(start), systemImage: "play").font(.caption).foregroundStyle(.secondary)
                        }
                        if let target = project.targetDate {
                            Label(Fmt.short(target), systemImage: "flag.checkered")
                                .font(.caption)
                                .foregroundStyle(target < .now && project.status.isOpen ? .red : .secondary)
                        }
                    }
                }
            }
            ProgressLine(value: project.progress, tint: Color(hex: project.colorHex))
        }
    }

    private func addMilestone() {
        let title = newMilestone.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        let milestone = Milestone(title: title)
        milestone.sortIndex = Date.now.timeIntervalSinceReferenceDate
        context.insert(milestone)
        milestone.project = project
        project.touch()
        newMilestone = ""
    }

    private func addLog() {
        let content = newLog.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        let log = ProgressLog(content: content)
        context.insert(log)
        log.project = project
        log.progressSnapshot = project.progress
        project.touch()
        newLog = ""
    }
}

struct MilestoneRow: View {
    @Bindable var milestone: Milestone
    @State private var editingDate = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation { milestone.isDone.toggle() }
            } label: {
                Image(systemName: milestone.isDone ? "flag.checkered.circle.fill" : "flag.circle")
                    .font(.title3)
                    .foregroundStyle(milestone.isDone ? .green : .secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(milestone.isDone ? "标记里程碑未完成" : "标记里程碑完成")
            VStack(alignment: .leading, spacing: 2) {
                Text(milestone.title).strikethrough(milestone.isDone)
                let count = (milestone.tasks ?? []).count
                if count > 0 {
                    Text("\(count) 个任务 · \(Fmt.percent(ProgressCalculator.progress(for: milestone)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                editingDate = true
            } label: {
                Text(milestone.dueDate.map(Fmt.day) ?? "设日期")
                    .font(.caption)
                    .foregroundStyle(isLate ? .red : .secondary)
            }
            .buttonStyle(.borderless)
            .popover(isPresented: $editingDate) {
                VStack {
                    DatePicker("截止", selection: Binding(
                        get: { milestone.dueDate ?? .now },
                        set: { milestone.dueDate = $0 }
                    ), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    Button("清除日期") { milestone.dueDate = nil; editingDate = false }
                }
                .padding()
                .frame(minWidth: 300)
                .presentationCompactAdaptation(.popover)
            }
        }
    }

    private var isLate: Bool {
        guard let due = milestone.dueDate, !milestone.isDone else { return false }
        return due < Calendar.current.startOfDay(for: .now)
    }
}

struct LogRow: View {
    let log: ProgressLog

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Fmt.dayMaybeTime(log.date)).font(.caption.weight(.semibold))
                if let snapshot = log.progressSnapshot {
                    Text(Fmt.percent(snapshot)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(LocalizedStringKey(log.content))
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }
}
