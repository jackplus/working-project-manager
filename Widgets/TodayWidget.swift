#if WIDGET_EXTENSION || DEBUG
import AppIntents
import PMCore
import SwiftUI
import WidgetKit

/// Today's to-dos with tap-to-complete checkboxes.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.today, provider: GlanceProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("今日任务")
        .description("今天要做的事，点圆圈直接完成。")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: GlanceEntry
    /// Lets the in-app debug gallery render other sizes (the environment value is read-only).
    var familyOverride: WidgetFamily?

    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var tasks: [GlanceSnapshot.TaskInfo] { entry.snapshot.todayTasks }
    private var limit: Int { family == .systemLarge ? 9 : 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if tasks.isEmpty {
                Spacer()
                Label("今天没有待办", systemImage: "checkmark.seal")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: family == .systemLarge ? 9 : 6) {
                    ForEach(tasks.prefix(limit)) { row($0) }
                }
                Spacer(minLength: 0)
                if tasks.count > limit {
                    Text("还有 \(tasks.count - limit) 项…").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(DeepLink.today.url)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("今日").font(.headline).widgetAccentable()
            Text(Fmt.weekdayHeader(entry.date)).font(.caption).foregroundStyle(.secondary)
            Spacer()
            if !tasks.isEmpty {
                Text("\(tasks.count) 项").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Link(destination: DeepLink.quickCapture.url) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(WidgetStyle.accent)
                    .widgetAccentable()
            }
            .accessibilityLabel("快速记录")
        }
    }

    private func row(_ task: GlanceSnapshot.TaskInfo) -> some View {
        HStack(spacing: 8) {
            Button(intent: CompleteTaskIntent(task: TaskEntity(id: task.id, title: task.title))) {
                Image(systemName: task.isCurrent ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(task.isCurrent ? WidgetStyle.now : .secondary)
                    .font(.body)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("完成「\(task.title)」")

            VStack(alignment: .leading, spacing: 0) {
                Text(task.title)
                    .font(.subheadline.weight(task.isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                    .privacySensitive()
                if family == .systemLarge, let name = task.projectName {
                    Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1).privacySensitive()
                }
            }
            Spacer(minLength: 4)
            if task.isCurrent {
                badge("正在做", color: WidgetStyle.now)
            } else if task.isOverdue {
                badge("逾期", color: .red)
            } else if task.isHighPriority {
                Image(systemName: "exclamationmark").font(.caption.weight(.bold)).foregroundStyle(.orange)
            } else if let color = task.projectColorHex {
                Circle().fill(Color(hex: color)).frame(width: 6, height: 6)
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: .capsule)
    }
}
#endif
