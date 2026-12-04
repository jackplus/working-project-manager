import PMCore
import SwiftData
import SwiftUI

// Editors keep their values in @State and only write to the model on save,
// so "取消" never leaves half-edited or empty objects behind.

// MARK: - Task

struct TaskEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\Project.sortIndex), SortDescriptor(\Project.createdAt)])
    private var allProjects: [Project]

    let task: TaskItem?

    @State private var title: String
    @State private var notes: String
    @State private var priority: Priority
    @State private var status: TaskStatus
    @State private var scheduledDate: Date?
    @State private var dueDate: Date?
    @State private var project: Project?
    @State private var milestone: Milestone?
    @State private var confirmDelete = false

    init(task: TaskItem? = nil, project: Project? = nil, date: Date? = nil) {
        self.task = task
        _title = State(initialValue: task?.title ?? "")
        _notes = State(initialValue: task?.notes ?? "")
        _priority = State(initialValue: task?.priority ?? .medium)
        _status = State(initialValue: task?.status ?? .todo)
        _scheduledDate = State(initialValue: task?.scheduledDate ?? date)
        _dueDate = State(initialValue: task?.dueDate)
        _project = State(initialValue: task?.project ?? project)
        _milestone = State(initialValue: task?.milestone)
    }

    private var projects: [Project] {
        allProjects.filter { $0.status.isOpen || $0 == project }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("任务标题", text: $title)
                    TextField("备注", text: $notes, axis: .vertical).lineLimit(2...8)
                }
                Section {
                    Picker("项目", selection: $project) {
                        Text("无（收件箱）").tag(Project?.none)
                        ForEach(projects) { Text($0.name).tag(Optional($0)) }
                    }
                    .onChange(of: project) { milestone = nil }
                    if let milestones = project?.milestones, !milestones.isEmpty {
                        Picker("里程碑", selection: $milestone) {
                            Text("无").tag(Milestone?.none)
                            ForEach(milestones.sorted { $0.sortIndex < $1.sortIndex }) {
                                Text($0.title).tag(Optional($0))
                            }
                        }
                    }
                    Picker("优先级", selection: $priority) {
                        ForEach(Priority.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if task != nil {
                        Picker("状态", selection: $status) {
                            ForEach(TaskStatus.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                Section("时间") {
                    OptionalDateRow(title: "计划日期", date: $scheduledDate)
                    OptionalDateRow(title: "截止日期", date: $dueDate)
                }
                if task != nil {
                    Section {
                        Button("删除任务", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(task == nil ? "新建任务" : "编辑任务")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("删除这个任务？", isPresented: $confirmDelete) {
                Button("删除", role: .destructive) {
                    if let task { context.delete(task) }
                    dismiss()
                }
            }
        }
        .macSheetFrame()
    }

    private func save() {
        let target: TaskItem
        if let task {
            target = task
        } else {
            target = TaskItem(title: "")
            context.insert(target)
        }
        target.title = title.trimmingCharacters(in: .whitespaces)
        target.notes = notes
        target.priority = priority
        target.scheduledDate = scheduledDate
        target.dueDate = dueDate
        target.project = project
        target.milestone = milestone
        if task != nil, target.status != status {
            if status != .doing { target.isCurrent = false }
            target.status = status
        }
        target.touch()
        dismiss()
    }
}

// MARK: - Meeting

struct MeetingEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\Project.sortIndex), SortDescriptor(\Project.createdAt)])
    private var allProjects: [Project]

    let meeting: Meeting?

    @State private var title: String
    @State private var startDate: Date
    @State private var duration: Int
    @State private var participants: String
    @State private var location: String
    @State private var agenda: String
    @State private var project: Project?
    @State private var status: MeetingStatus
    @State private var confirmDelete = false

    static let durations = [15, 30, 45, 60, 90, 120, 180]

    init(meeting: Meeting? = nil, project: Project? = nil, date: Date? = nil) {
        self.meeting = meeting
        let defaultStart: Date = {
            let cal = Calendar.current
            if let date {
                return cal.date(bySettingHour: 10, minute: 0, second: 0, of: date) ?? date
            }
            let hour = cal.dateInterval(of: .hour, for: .now)!.start
            return cal.date(byAdding: .hour, value: 1, to: hour)!
        }()
        _title = State(initialValue: meeting?.title ?? "")
        _startDate = State(initialValue: meeting?.startDate ?? defaultStart)
        _duration = State(initialValue: meeting?.durationMinutes ?? 30)
        _participants = State(initialValue: meeting?.participants ?? "")
        _location = State(initialValue: meeting?.location ?? "")
        _agenda = State(initialValue: meeting?.agenda ?? "")
        _project = State(initialValue: meeting?.project ?? project)
        _status = State(initialValue: meeting?.status ?? .planned)
    }

    private var projects: [Project] {
        allProjects.filter { $0.status.isOpen || $0 == project }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("会议主题", text: $title)
                    TextField("参与人（如：张三, 李四）", text: $participants)
                    TextField("地点或会议链接", text: $location)
                }
                Section("时间") {
                    DatePicker("开始", selection: $startDate)
                    Picker("时长", selection: $duration) {
                        ForEach(Self.durations, id: \.self) { Text("\($0) 分钟").tag($0) }
                        if !Self.durations.contains(duration) { Text("\(duration) 分钟").tag(duration) }
                    }
                }
                Section {
                    Picker("项目", selection: $project) {
                        Text("无").tag(Project?.none)
                        ForEach(projects) { Text($0.name).tag(Optional($0)) }
                    }
                    if meeting != nil {
                        Picker("状态", selection: $status) {
                            ForEach(MeetingStatus.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                Section("议题") {
                    TextField("要讨论的内容", text: $agenda, axis: .vertical).lineLimit(3...10)
                }
                if meeting != nil {
                    Section {
                        Button("删除会议", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(meeting == nil ? "新建会议" : "编辑会议")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("删除这个会议？行动项会保留。", isPresented: $confirmDelete) {
                Button("删除", role: .destructive) {
                    if let meeting { context.delete(meeting) }
                    dismiss()
                }
            }
        }
        .macSheetFrame()
    }

    private func save() {
        let target: Meeting
        if let meeting {
            target = meeting
        } else {
            target = Meeting(title: "", startDate: startDate)
            context.insert(target)
        }
        target.title = title.trimmingCharacters(in: .whitespaces)
        target.startDate = startDate
        target.durationMinutes = duration
        target.participants = participants
        target.location = location
        target.agenda = agenda
        target.project = project
        target.status = status
        target.touch()
        dismiss()
    }
}

// MARK: - Project

struct ProjectEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let project: Project?
    var onDelete: (() -> Void)?

    @State private var name: String
    @State private var summary: String
    @State private var status: ProjectStatus
    @State private var priority: Priority
    @State private var colorHex: String
    @State private var icon: String
    @State private var startDate: Date?
    @State private var targetDate: Date?
    @State private var progressMode: ProgressMode
    @State private var manualProgress: Double
    @State private var confirmDelete = false

    init(project: Project? = nil, onDelete: (() -> Void)? = nil) {
        self.project = project
        self.onDelete = onDelete
        _name = State(initialValue: project?.name ?? "")
        _summary = State(initialValue: project?.summary ?? "")
        _status = State(initialValue: project?.status ?? .active)
        _priority = State(initialValue: project?.priority ?? .medium)
        _colorHex = State(initialValue: project?.colorHex ?? ProjectStyle.colors[0])
        _icon = State(initialValue: project?.icon ?? "folder")
        _startDate = State(initialValue: project?.startDate)
        _targetDate = State(initialValue: project?.targetDate)
        _progressMode = State(initialValue: project?.progressMode ?? .automatic)
        _manualProgress = State(initialValue: project?.manualProgress ?? 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("项目名称", text: $name)
                    TextField("一句话描述", text: $summary, axis: .vertical).lineLimit(1...4)
                }
                Section("外观") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                        ForEach(ProjectStyle.colors, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 26, height: 26)
                                .overlay {
                                    if hex == colorHex {
                                        Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture { colorHex = hex }
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 10) {
                        ForEach(ProjectStyle.icons, id: \.self) { symbol in
                            Image(systemName: symbol)
                                .frame(width: 32, height: 32)
                                .foregroundStyle(symbol == icon ? .white : .primary)
                                .background(symbol == icon ? Color(hex: colorHex) : .clear,
                                            in: RoundedRectangle(cornerRadius: 8))
                                .onTapGesture { icon = symbol }
                        }
                    }
                }
                Section {
                    Picker("状态", selection: $status) {
                        ForEach(ProjectStatus.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("优先级", selection: $priority) {
                        ForEach(Priority.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("时间") {
                    OptionalDateRow(title: "开始日期", date: $startDate)
                    OptionalDateRow(title: "目标完成", date: $targetDate)
                }
                Section("进度") {
                    Picker("计算方式", selection: $progressMode) {
                        ForEach(ProgressMode.allCases) { Text($0.title).tag($0) }
                    }
                    if progressMode == .manual {
                        HStack {
                            Slider(value: $manualProgress, in: 0...1, step: 0.05)
                            Text(Fmt.percent(manualProgress)).monospacedDigit().frame(width: 44)
                        }
                    }
                }
                if project != nil {
                    Section {
                        Button("删除项目", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(project == nil ? "新建项目" : "编辑项目")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("删除项目会同时删除其任务、里程碑和进展日志，会议会保留。",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除项目", role: .destructive) {
                    if let project { context.delete(project) }
                    dismiss()
                    onDelete?()
                }
            }
        }
        .macSheetFrame(height: 640)
    }

    private func save() {
        let target: Project
        if let project {
            target = project
        } else {
            target = Project(name: "")
            target.sortIndex = Date.now.timeIntervalSinceReferenceDate
            context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.summary = summary
        target.status = status
        target.priority = priority
        target.colorHex = colorHex
        target.icon = icon
        target.startDate = startDate
        target.targetDate = targetDate
        target.progressMode = progressMode
        target.manualProgress = manualProgress
        target.touch()
        dismiss()
    }
}
