import PMCore
import SwiftData
import SwiftUI

struct ProjectListView: View {
    @Environment(AppRouter.self) private var router
    @Query(sort: [SortDescriptor(\Project.sortIndex), SortDescriptor(\Project.createdAt)])
    private var projects: [Project]
    @State private var showClosed = false

    var body: some View {
        let open = projects.filter { $0.status.isOpen }
            .sorted { ($0.status == .active ? 0 : 1, -$0.priorityRaw) < ($1.status == .active ? 0 : 1, -$1.priorityRaw) }
        let closed = projects.filter { !$0.status.isOpen }

        Group {
            if projects.isEmpty {
                ContentUnavailableView {
                    Label("还没有项目", systemImage: "folder")
                } description: {
                    Text("创建项目来追踪里程碑、任务和进展。")
                } actions: {
                    Button("新建项目") { router.newItem = .project }.buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    Section("进行中") {
                        if open.isEmpty { EmptyRow(text: "没有进行中的项目") }
                        ForEach(open) { project in
                            NavigationLink(value: project) { ProjectRow(project: project) }
                        }
                    }
                    if !closed.isEmpty {
                        Section {
                            if showClosed {
                                ForEach(closed) { project in
                                    NavigationLink(value: project) { ProjectRow(project: project) }
                                }
                            }
                        } header: {
                            Button {
                                withAnimation { showClosed.toggle() }
                            } label: {
                                Label("已完成 / 归档 \(closed.count)",
                                      systemImage: showClosed ? "chevron.down" : "chevron.right")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle("项目")
        .toolbar {
            ToolbarItem {
                Button("新建项目", systemImage: "folder.badge.plus") { router.newItem = .project }
            }
        }
    }
}

struct ProjectRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let project: Project

    var body: some View {
        let open = MeetingService.visibleTasks(project.tasks ?? []).filter(\.isOpen)
        let nextMilestone = (project.milestones ?? [])
            .filter { !$0.isDone }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
            .first

        HStack(alignment: .top, spacing: 12) {
            ProjectIcon(project: project)
            VStack(alignment: .leading, spacing: 5) {
                AdaptiveStack {
                    Text(project.name).font(.headline)
                    if project.status != .active {
                        Text(project.status.title)
                            .font(.caption2)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                    if !typeSize.isAccessibilitySize { Spacer() }
                    if let target = project.targetDate {
                        Text(Fmt.day(target)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                ProgressLine(value: project.progress, tint: Color(hex: project.colorHex))
                AdaptiveStack(spacing: 10) {
                    Label("\(open.count) 个待办", systemImage: "checklist")
                    if let nextMilestone {
                        Label(nextMilestone.title, systemImage: "flag.checkered")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(typeSize.metaLineLimit)
            }
        }
        .padding(.vertical, 2)
    }
}
