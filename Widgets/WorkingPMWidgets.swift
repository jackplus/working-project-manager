import AppIntents
import SwiftUI
import WidgetKit

@main
struct WorkingPMWidgets: WidgetBundle {
    var body: some Widget {
        NowWidget()
        TodayWidget()
        QuickCaptureControl()
    }
}

/// Control Center / Lock Screen / Action button: open quick capture.
struct QuickCaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.quickAddControl) {
            ControlWidgetButton(action: OpenQuickCaptureIntent()) {
                Label("快速记录", systemImage: "square.and.pencil")
            }
        }
        .displayName("快速记录")
        .description("打开 working PM，直接记下任务、会议或进展。")
    }
}

#if DEBUG
#Preview("Now – medium", as: .systemMedium) {
    NowWidget()
} timeline: {
    GlanceEntry(date: .now, snapshot: .placeholder())
}

#Preview("Today – large", as: .systemLarge) {
    TodayWidget()
} timeline: {
    GlanceEntry(date: .now, snapshot: .placeholder())
}
#endif
