import PMCore
import SwiftUI

/// One-line capture used by the iPhone sheet (widgets, Control Center, Action button)
/// and the Mac floating panel (global hotkey). Stays open so several items can be added.
struct QuickCaptureView: View {
    @State private var added: [Added] = []

    private struct Added: Identifiable {
        let id = UUID()
        let icon: String
        let text: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuickAddField(placeholder: "明天下午3点 和张三沟通 #项目 !高", autoFocus: true) { result in
                withAnimation { added.insert(Self.describe(result), at: 0) }
            }
            .padding(12)
            .background(.background.secondary, in: .rect(cornerRadius: 12))

            if added.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("一句话记下任务、会议或进展：")
                    Text("· 周五 提交方案 !高")
                    Text("· 明天上午10点 和设计对齐首页 #官网")
                    Text("· 进展: 完成登录模块 #working PM")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(added.prefix(5)) { item in
                        Label(item.text, systemImage: item.icon)
                            .font(.callout)
                            .lineLimit(1)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private static func describe(_ result: QuickEntryResult) -> Added {
        switch result {
        case let .task(task):
            let when = task.planDate.map { " · \(Fmt.dayMaybeTime($0))" } ?? ""
            return Added(icon: "checkmark.circle.fill", text: "任务「\(task.title)」\(when)")
        case let .meeting(meeting):
            return Added(icon: "person.2.fill", text: "会议「\(meeting.title)」· \(Fmt.dayTime(meeting.startDate))")
        case let .progressLog(log):
            return Added(icon: "chart.line.uptrend.xyaxis", text: "进展 · \(log.project?.name ?? "")")
        }
    }
}

#if os(iOS)
struct QuickCaptureSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                QuickCaptureView().padding()
            }
            .navigationTitle("快速记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
#endif
