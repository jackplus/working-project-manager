import PMCore
import SwiftData
import SwiftUI

struct MeetingDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var meeting: Meeting

    @State private var editing = false
    @State private var newActionItem = ""
    @State private var generatedMessage: String?

    var body: some View {
        let actionItems = MeetingService.visibleTasks(meeting.actionItems ?? []).sorted { $0.createdAt < $1.createdAt }

        List {
            Section {
                Label("\(Fmt.dayTime(meeting.startDate)) – \(Fmt.time(meeting.endDate))（\(meeting.durationMinutes) 分钟）",
                      systemImage: "clock")
                if !meeting.participants.isEmpty {
                    Label(meeting.participants, systemImage: "person.2")
                }
                if !meeting.location.isEmpty {
                    if let url = URL(string: meeting.location), url.scheme?.hasPrefix("http") == true {
                        Link(destination: url) { Label(meeting.location, systemImage: "link") }
                    } else {
                        Label(meeting.location, systemImage: "mappin.and.ellipse")
                    }
                }
                if let project = meeting.project {
                    NavigationLink(value: project) { ProjectTag(project: project) }
                        .contextMenu {
                            ProjectChoiceMenu(current: project) { MeetingService.setProject($0, for: meeting) }
                        }
                } else {
                    ProjectChoiceMenu(current: nil) { MeetingService.setProject($0, for: meeting) }
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.secondary)
                }
                Picker("状态", selection: $meeting.status) {
                    ForEach(MeetingStatus.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("议题") {
                TextField("要讨论的内容", text: $meeting.agenda, axis: .vertical)
                    .lineLimit(2...12)
                    .textFieldStyle(.plain)
            }

            Section {
                TextField("会议纪要（用「- [ ] 事项」记录待办）", text: $meeting.notes, axis: .vertical)
                    .lineLimit(4...30)
                    .textFieldStyle(.plain)
                    .font(.body.monospaced())
                Button("从纪要生成行动项", systemImage: "wand.and.stars", action: generateActionItems)
                    .disabled(MeetingService.actionItemTitles(inNotes: meeting.notes).isEmpty)
                if let generatedMessage {
                    Text(generatedMessage).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("纪要")
            }

            Section("行动项 · \(actionItems.filter(\.isOpen).count) 个待办") {
                ForEach(actionItems) { TaskRow(task: $0, showProject: false) }
                HStack {
                    Image(systemName: "plus").foregroundStyle(.secondary)
                    TextField("添加行动项", text: $newActionItem)
                        .textFieldStyle(.plain)
                        .onSubmit(addActionItem)
                }
            }
        }
        .navigationTitle(meeting.title)
        .toolbar {
            if meeting.status == .planned && meeting.startDate <= .now {
                ToolbarItem {
                    Button("标记已开", systemImage: "checkmark.seal") { meeting.status = .held }
                }
            }
            ToolbarItem { Button("编辑", systemImage: "pencil") { editing = true } }
        }
        .sheet(isPresented: $editing) { MeetingEditor(meeting: meeting) }
        .onChange(of: meeting.isDeleted) { if meeting.isDeleted { dismiss() } }
    }

    private func addActionItem() {
        let title = newActionItem.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        MeetingService.addActionItem(title, to: meeting, in: context)
        newActionItem = ""
    }

    private func generateActionItems() {
        let created = MeetingService.createActionItemsFromNotes(of: meeting, in: context)
        generatedMessage = created.isEmpty ? "没有新的行动项（已全部生成过）" : "已生成 \(created.count) 个行动项"
        if meeting.status == .planned && meeting.startDate <= .now { meeting.status = .held }
    }
}
