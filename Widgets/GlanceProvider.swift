#if WIDGET_EXTENSION || DEBUG
import PMCore
import SwiftUI
import WidgetKit

struct GlanceEntry: TimelineEntry {
    let date: Date
    let snapshot: GlanceSnapshot
}

/// Reads the shared App Group store. The app reloads timelines after every change it makes
/// (and after iCloud imports); otherwise we refresh when a meeting starts/ends or at midnight.
struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry {
        GlanceEntry(date: .now, snapshot: .placeholder())
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (GlanceEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { @MainActor in completion(Self.load()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<GlanceEntry>) -> Void) {
        Task { @MainActor in
            let entry = Self.load()
            // Countdown texts update by themselves; content only changes at `nextChange`.
            let refresh = min(entry.snapshot.nextChange, entry.date.addingTimeInterval(30 * 60))
            completion(Timeline(entries: [entry], policy: .after(refresh)))
        }
    }

    @MainActor
    static func load(now: Date = .now) -> GlanceEntry {
        let snapshot = (try? GlanceSnapshot.make(in: SharedStore.context, now: now))
            ?? GlanceSnapshot(date: now, nextChange: now.addingTimeInterval(15 * 60))
        return GlanceEntry(date: now, snapshot: snapshot)
    }
}

enum WidgetStyle {
    static let accent = Color(hex: "#5B6CFF")
    static let now = Color(hex: "#FF7A45")
}
#endif
