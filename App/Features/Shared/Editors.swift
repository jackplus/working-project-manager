import PMCore
import SwiftData
import SwiftUI

// Keep the original snapshot for the lifetime of the form so incoming updates
// to untouched fields survive a save.
private extension PersistentModel {
    var isAvailableForEditing: Bool { modelContext != nil && !isDeleted }
}

// MARK: - Task

struct TaskEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\Project.sortIndex), SortDescriptor(\Project.createdAt)])
    private var allProjects: [Project]
    @Query(sort: \Meeting.startDate, order: .reverse) private var allMeetings: [Meeting]

    let task: TaskItem?

    private struct Fields {
        var title: String
        var notes: String
        var priority: Priority
        var status: TaskStatus
        var scheduledDate: Date?
        var dueDate: Date?
        var project: Project?
        var milestone: Milestone?
        var meeting: Meeting?
    }

    @State private var original: Fields
    @State private var draft: Fields
    @State private var confirmDelete = false
    @State private var recordUnavailable = false

    init(task: TaskItem? = nil, project: Project? = nil, date: Date? = nil) {
        self.task = task
        let fields = Fields(
            title: task?.title ?? "",
            notes: task?.notes ?? "",
            priority: task?.priority ?? .medium,
            status: task?.status ?? .todo,
            scheduledDate: task?.scheduledDate(in: .current) ?? date,
            dueDate: task?.dueDate(in: .current),
            project: task?.project ?? project,
            milestone: task?.milestone,
            meeting: task?.sourceMeeting
        )
        _original = State(initialValue: fields)
        _draft = State(initialValue: fields)
    }

    private var projects: [Project] {
        allProjects.filter { $0.status.isOpen || $0 == draft.project }
    }

    /// Meetings worth offering: the selected project's (or recent and upcoming ones when there is
    /// no project), plus whichever is linked already.
    private var meetings: [Meeting] {
        let monthAgo = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
        let candidates = allMeetings.filter { m in
            m.status != .cancelled && (draft.project.map { m.project == $0 } ?? (m.startDate >= monthAgo))
        }
        let list = Array(candidates.prefix(30))
        if let linked = draft.meeting, linked.isAvailableForEditing, !list.contains(linked) { return [linked] + list }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("任务标题", text: $draft.title)
                    TextField("备注", text: $draft.notes, axis: .vertical).lineLimit(2...8)
                }
                Section {
                    Picker("项目", selection: $draft.project) {
                        Text("无项目").tag(Project?.none)
                        ForEach(projects) { Text($0.name).tag(Optional($0)) }
                    }
                    .onChange(of: draft.project) {
                        if draft.milestone?.project != draft.project { draft.milestone = nil }
                    }
                    if let milestones = draft.project?.milestones, !milestones.isEmpty {
                        Picker("里程碑", selection: $draft.milestone) {
                            Text("无").tag(Milestone?.none)
                            ForEach(milestones.sorted { $0.sortIndex < $1.sortIndex }) {
                                Text($0.title).tag(Optional($0))
                            }
                        }
                    }
                    Picker("关联会议", selection: $draft.meeting) {
                        Text("无").tag(Meeting?.none)
                        ForEach(meetings) { m in
                            Text("\(Fmt.day(m.startDate)) \(m.title)").tag(Optional(m))
                        }
                    }
                    .onChange(of: draft.meeting) {
                        // Picking a project meeting files a loose task under that project too.
                        if draft.project == nil, let project = draft.meeting?.project, project.status.isOpen {
                            draft.project = project
                        }
                    }
                } header: {
                    Text("归属（可选）")
                } footer: {
                    Text("任务可以不属于任何项目；选了会议的任务会出现在该会议的行动项里。")
                }
                Section {
                    Picker("优先级", selection: $draft.priority) {
                        ForEach(Priority.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if task != nil {
                        Picker("状态", selection: $draft.status) {
                            ForEach(TaskStatus.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                Section("时间") {
                    OptionalDateRow(title: "计划日期", date: $draft.scheduledDate)
                    OptionalDateRow(title: "截止日期", date: $draft.dueDate)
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
                    Button("保存", action: save).disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("删除这个任务？", isPresented: $confirmDelete) {
                Button("删除", role: .destructive) {
                    if let task {
                        try? CurrentTaskService.stopIfCurrent(task, in: context)
                        MeetingService.deleteTask(task, in: context)
                    }
                    dismiss()
                }
            }
        }
        .alert("无法保存任务", isPresented: $recordUnavailable) {
            Button("好", role: .cancel) {}
        } message: {
            Text("此任务已删除，或所选项目及里程碑已变更。")
        }
        .macSheetFrame()
    }

    private func save() {
        guard task?.isAvailableForEditing != false else {
            recordUnavailable = true
            return
        }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectChanged = draft.project != original.project
        let milestoneChanged = draft.milestone != original.milestone
        let meetingChanged = draft.meeting != original.meeting
        let selectedProject = projectChanged || task == nil ? draft.project : task?.project
        if projectChanged || milestoneChanged || task == nil {
            if selectedProject?.isAvailableForEditing == false ||
                ((milestoneChanged || task == nil) && draft.milestone?.isAvailableForEditing == false) ||
                ((milestoneChanged || task == nil) && draft.milestone != nil && draft.milestone?.project != selectedProject) {
                recordUnavailable = true
                return
            }
        }
        if (meetingChanged || task == nil), draft.meeting?.isAvailableForEditing == false {
            recordUnavailable = true
            return
        }

        if let task {
            if draft.status != original.status, draft.status != .doing {
                try? CurrentTaskService.stopIfCurrent(task, in: context)
            }
            var changes = EditChanges(task, original: original, draft: draft)
            changes.apply(\.title) { _ in
                MeetingService.preserveActionItemOrigin(for: task)
                task.title = title
            }
            changes.apply(\.notes, to: \.notes)
            changes.apply(\.priority, to: \.priority)
            changes.apply(\.scheduledDate) { task.schedule(on: $0, hasTime: task.hasScheduledTime) }
            changes.apply(\.dueDate) { task.setDueDay($0) }
            changes.apply(\.project, to: \.project)
            if projectChanged, task.milestone?.project != task.project {
                task.milestone = nil
            }
            changes.apply(\.milestone, to: \.milestone)
            changes.apply(\.meeting) { meeting in
                MeetingService.setMeeting(meeting, for: task, in: context)
            }
            changes.apply(\.status) { status in
                if status != .doing { task.isCurrent = false }
                task.status = status
            }
            if changes.hasChanges { task.touch() }
        } else {
            let task = TaskItem(title: title, notes: draft.notes, priority: draft.priority, project: draft.project)
            task.schedule(on: draft.scheduledDate)
            task.setDueDay(draft.dueDate)
            task.milestone = draft.milestone
            context.insert(task)
            if let meeting = draft.meeting {
                task.sourceMeeting = meeting
                meeting.touch()
            }
        }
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

    private struct Fields {
        var title: String
        var startDate: Date
        var duration: Int
        var participants: String
        var location: String
        var agenda: String
        var project: Project?
        var status: MeetingStatus
    }

    @State private var original: Fields
    @State private var draft: Fields
    @State private var confirmDelete = false
    @State private var recordUnavailable = false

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
        let fields = Fields(
            title: meeting?.title ?? "",
            startDate: meeting?.startDate ?? defaultStart,
            duration: meeting?.durationMinutes ?? 30,
            participants: meeting?.participants ?? "",
            location: meeting?.location ?? "",
            agenda: meeting?.agenda ?? "",
            project: meeting?.project ?? project,
            status: meeting?.status ?? .planned
        )
        _original = State(initialValue: fields)
        _draft = State(initialValue: fields)
    }

    private var projects: [Project] {
        allProjects.filter { $0.status.isOpen || $0 == draft.project }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("会议主题", text: $draft.title)
                    TextField("参与人（如：张三, 李四）", text: $draft.participants)
                    TextField("地点或会议链接", text: $draft.location)
                }
                Section("时间") {
                    DatePicker("开始", selection: $draft.startDate)
                    Picker("时长", selection: $draft.duration) {
                        ForEach(Self.durations, id: \.self) { Text("\($0) 分钟").tag($0) }
                        if !Self.durations.contains(draft.duration) { Text("\(draft.duration) 分钟").tag(draft.duration) }
                    }
                }
                Section {
                    Picker("项目", selection: $draft.project) {
                        Text("无项目").tag(Project?.none)
                        ForEach(projects) { Text($0.name).tag(Optional($0)) }
                    }
                    if meeting != nil {
                        Picker("状态", selection: $draft.status) {
                            ForEach(MeetingStatus.allCases) { Text($0.title).tag($0) }
                        }
                    }
                } footer: {
                    if meeting?.actionItems?.contains(where: \.isOpen) == true, draft.project != original.project {
                        Text("未完成的行动项会一起移到新项目。")
                    }
                }
                Section("议题") {
                    TextField("要讨论的内容", text: $draft.agenda, axis: .vertical).lineLimit(3...10)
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
                    Button("保存", action: save).disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("删除这个会议？行动项会保留。", isPresented: $confirmDelete) {
                Button("删除", role: .destructive) {
                    if let meeting { MeetingService.deleteMeeting(meeting, in: context) }
                    dismiss()
                }
            }
        }
        .alert("会议或所选项目已删除", isPresented: $recordUnavailable) {
            Button("好", role: .cancel) {}
        }
        .macSheetFrame()
    }

    private func save() {
        let usesSelectedProject = meeting == nil || draft.project != original.project
        guard meeting?.isAvailableForEditing != false,
              !usesSelectedProject || draft.project?.isAvailableForEditing != false else {
            recordUnavailable = true
            return
        }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let meeting {
            var changes = EditChanges(meeting, original: original, draft: draft)
            changes.apply(\.title) { _ in meeting.title = title }
            changes.apply(\.startDate, to: \.startDate)
            changes.apply(\.duration, to: \.durationMinutes)
            changes.apply(\.participants, to: \.participants)
            changes.apply(\.location, to: \.location)
            changes.apply(\.agenda, to: \.agenda)
            changes.apply(\.project) { MeetingService.setProject($0, for: meeting) }
            changes.apply(\.status, to: \.status)
            if changes.hasChanges { meeting.touch() }
        } else {
            context.insert(Meeting(
                title: title, startDate: draft.startDate, durationMinutes: draft.duration,
                participants: draft.participants, location: draft.location, agenda: draft.agenda, project: draft.project
            ))
        }
        dismiss()
    }
}

// MARK: - Project

struct ProjectEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let project: Project?
    var onDelete: (() -> Void)?

    private struct Fields {
        var name: String
        var summary: String
        var status: ProjectStatus
        var priority: Priority
        var colorHex: String
        var icon: String
        var startDate: Date?
        var targetDate: Date?
        var progressMode: ProgressMode
        var manualProgress: Double
    }

    @State private var original: Fields
    @State private var draft: Fields
    @State private var confirmDelete = false
    @State private var recordUnavailable = false

    init(project: Project? = nil, onDelete: (() -> Void)? = nil) {
        self.project = project
        self.onDelete = onDelete
        let fields = Fields(
            name: project?.name ?? "",
            summary: project?.summary ?? "",
            status: project?.status ?? .active,
            priority: project?.priority ?? .medium,
            colorHex: project?.colorHex ?? ProjectStyle.colors[0],
            icon: project?.icon ?? "folder",
            startDate: project?.startDate,
            targetDate: project?.targetDate,
            progressMode: project?.progressMode ?? .automatic,
            manualProgress: project?.manualProgress ?? 0
        )
        _original = State(initialValue: fields)
        _draft = State(initialValue: fields)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("项目名称", text: $draft.name)
                    TextField("一句话描述", text: $draft.summary, axis: .vertical).lineLimit(1...4)
                }
                Section("外观") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                        ForEach(ProjectStyle.colors, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 26, height: 26)
                                .overlay {
                                    if hex == draft.colorHex {
                                        Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture { draft.colorHex = hex }
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 10) {
                        ForEach(ProjectStyle.icons, id: \.self) { symbol in
                            Image(systemName: symbol)
                                .frame(width: 32, height: 32)
                                .foregroundStyle(symbol == draft.icon ? .white : .primary)
                                .background(symbol == draft.icon ? Color(hex: draft.colorHex) : .clear,
                                            in: RoundedRectangle(cornerRadius: 8))
                                .onTapGesture { draft.icon = symbol }
                        }
                    }
                }
                Section {
                    Picker("状态", selection: $draft.status) {
                        ForEach(ProjectStatus.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("优先级", selection: $draft.priority) {
                        ForEach(Priority.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("时间") {
                    OptionalDateRow(title: "开始日期", date: $draft.startDate)
                    OptionalDateRow(title: "目标完成", date: $draft.targetDate)
                }
                Section("进度") {
                    Picker("计算方式", selection: $draft.progressMode) {
                        ForEach(ProgressMode.allCases) { Text($0.title).tag($0) }
                    }
                    if draft.progressMode == .manual {
                        HStack {
                            Slider(value: $draft.manualProgress, in: 0...1, step: 0.05)
                            Text(Fmt.percent(draft.manualProgress)).monospacedDigit().frame(width: 44)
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
                    Button("保存", action: save).disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("删除项目会同时删除其任务、里程碑和进展日志，会议会保留。",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除项目", role: .destructive) {
                    if let project {
                        if let current = try? CurrentTaskService.current(in: context), current.project == project {
                            try? CurrentTaskService.stopIfCurrent(current, in: context)
                        }
                        context.delete(project)
                    }
                    dismiss()
                    onDelete?()
                }
            }
        }
        .alert("项目已删除", isPresented: $recordUnavailable) {
            Button("好", role: .cancel) {}
        }
        .macSheetFrame(height: 640)
    }

    private func save() {
        guard project?.isAvailableForEditing != false else {
            recordUnavailable = true
            return
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let project {
            var changes = EditChanges(project, original: original, draft: draft)
            changes.apply(\.name) { _ in project.name = name }
            changes.apply(\.summary, to: \.summary)
            changes.apply(\.status, to: \.status)
            changes.apply(\.priority, to: \.priority)
            changes.apply(\.colorHex, to: \.colorHex)
            changes.apply(\.icon, to: \.icon)
            changes.apply(\.startDate, to: \.startDate)
            changes.apply(\.targetDate, to: \.targetDate)
            changes.apply(\.progressMode, to: \.progressMode)
            changes.apply(\.manualProgress, to: \.manualProgress)
            if changes.hasChanges { project.touch() }
        } else {
            let project = Project(
                name: name, summary: draft.summary, status: draft.status, priority: draft.priority,
                colorHex: draft.colorHex, icon: draft.icon, startDate: draft.startDate, targetDate: draft.targetDate
            )
            project.sortIndex = Date.now.timeIntervalSinceReferenceDate
            project.progressMode = draft.progressMode
            project.manualProgress = draft.manualProgress
            context.insert(project)
        }
        dismiss()
    }
}
