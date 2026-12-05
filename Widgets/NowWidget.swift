#if WIDGET_EXTENSION || DEBUG
import AppIntents
import PMCore
import SwiftUI
import WidgetKit

/// "正在做 · 下一个会议": the two things to know at a glance.
struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.now, provider: GlanceProvider()) { entry in
            NowWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("正在做 · 下一个会议")
        .description("当前任务和下一次会议/沟通，一眼可见。")
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular]
        #else
        [.systemSmall, .systemMedium]
        #endif
    }
}

struct NowWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: GlanceEntry
    /// Lets the in-app debug gallery render other sizes (the environment value is read-only).
    var familyOverride: WidgetFamily?

    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var s: GlanceSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        #if os(iOS)
        case .accessoryInline: inline
        case .accessoryRectangular: rectangular
        case .accessoryCircular: circular
        #endif
        case .systemMedium: medium
        default: small
        }
    }

    // MARK: Home screen / desktop

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            taskBlock(compact: true)
            Spacer(minLength: 4)
            if let m = s.nextMeeting {
                meetingLine(m)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(DeepLink.today.url)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                taskBlock(compact: false)
                Spacer(minLength: 0)
                taskButtons
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                caption("下一个会议", systemImage: "person.2.fill", color: .secondary)
                if let m = s.nextMeeting {
                    Text(m.title).font(.subheadline.weight(.semibold)).lineLimit(2).privacySensitive()
                    meetingTime(m).font(.caption)
                    if !m.participants.isEmpty {
                        Text(m.participants).font(.caption2).foregroundStyle(.secondary).lineLimit(1).privacySensitive()
                    }
                    Spacer(minLength: 0)
                    if s.meetingsLeftToday > 1 {
                        Text("今天还有 \(s.meetingsLeftToday - 1) 个会").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text("暂无安排").font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(DeepLink.meetings.url)
        }
    }

    @ViewBuilder
    private func taskBlock(compact: Bool) -> some View {
        if let task = s.current {
            caption("正在做", systemImage: "scope", color: WidgetStyle.now)
            Text(task.title)
                .font(compact ? .headline : .title3.weight(.semibold))
                .lineLimit(compact ? 3 : 2)
                .privacySensitive()
            projectLine(task)
        } else if let task = s.suggestion {
            caption("接下来", systemImage: "arrow.forward.circle", color: WidgetStyle.accent)
            Text(task.title).font(.headline).lineLimit(compact ? 3 : 2).privacySensitive()
            projectLine(task)
        } else {
            caption("今日", systemImage: "checkmark.circle", color: WidgetStyle.accent)
            Text("没有待办").font(.headline)
            Text("享受一下 ☕️").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var taskButtons: some View {
        HStack(spacing: 8) {
            if let task = s.current {
                Button(intent: CompleteTaskIntent(task: TaskEntity(id: task.id, title: task.title))) {
                    Label("完成", systemImage: "checkmark")
                }
                .tint(WidgetStyle.now)
            } else if let task = s.suggestion {
                Button(intent: StartTaskIntent(task: TaskEntity(id: task.id, title: task.title))) {
                    Label("开始", systemImage: "play.fill")
                }
                .tint(WidgetStyle.accent)
            }
            if s.remainingCount > 0 {
                Text("还有 \(s.remainingCount) 项").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.borderedProminent)
    }

    @ViewBuilder
    private func projectLine(_ task: GlanceSnapshot.TaskInfo) -> some View {
        if let name = task.projectName {
            HStack(spacing: 4) {
                Circle().fill(Color(hex: task.projectColorHex ?? "#4F7DF3")).frame(width: 6, height: 6)
                Text(name).lineLimit(1).privacySensitive()
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private func meetingLine(_ m: GlanceSnapshot.MeetingInfo) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(m.title, systemImage: "person.2.fill").lineLimit(1)
                .font(.caption.weight(.medium))
                .privacySensitive()
            meetingTime(m).font(.caption2)
        }
    }

    /// "进行中 · 剩 12 分钟" / "15:00 · 25 分钟后" / "明天 10:00", counting down live.
    @ViewBuilder
    private func meetingTime(_ m: GlanceSnapshot.MeetingInfo) -> some View {
        let now = entry.date
        if m.isLive(at: now) {
            HStack(spacing: 2) {
                Text("进行中 · 剩")
                Text(m.end, style: .relative)
            }
            .foregroundStyle(WidgetStyle.now)
        } else if m.start.timeIntervalSince(now) < 3 * 3600 {
            HStack(spacing: 2) {
                Text("\(Fmt.time(m.start)) ·")
                Text(m.start, style: .relative)
                Text("后")
            }
            .foregroundStyle(m.start.timeIntervalSince(now) < 15 * 60 ? WidgetStyle.now : .secondary)
        } else {
            Text(Fmt.dayTime(m.start)).foregroundStyle(.secondary)
        }
    }

    private func caption(_ text: String, systemImage: String, color: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .widgetAccentable()
    }

    // MARK: Lock screen

    #if os(iOS)
    @ViewBuilder
    private var inline: some View {
        if let task = s.current {
            Label(task.title, systemImage: "scope").privacySensitive()
        } else if let m = s.nextMeeting {
            Label("\(Fmt.time(m.start)) \(m.title)", systemImage: "person.2").privacySensitive()
        } else {
            Label("今日无待办", systemImage: "checkmark.circle")
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let task = s.current ?? s.suggestion {
                Label(task.title, systemImage: s.current != nil ? "scope" : "arrow.forward.circle")
                    .font(.headline)
                    .lineLimit(1)
                    .widgetAccentable()
                    .privacySensitive()
            } else {
                Text("今日无待办").font(.headline)
            }
            if let m = s.nextMeeting {
                Text("\(m.isLive(at: entry.date) ? "进行中" : Fmt.time(m.start)) \(m.title)")
                    .lineLimit(1)
                    .privacySensitive()
            }
            if s.remainingCount > 0 {
                Text("还有 \(s.remainingCount) 项任务").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text("\(s.remainingCount + (s.current == nil ? 0 : 1))").font(.title2.weight(.semibold))
                Text("待办").font(.caption2)
            }
        }
    }
    #endif
}
#endif
