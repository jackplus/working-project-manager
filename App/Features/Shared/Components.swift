import PMCore
import SwiftData
import SwiftUI


/// Horizontal at regular text sizes; stacks vertically at accessibility sizes so rows
/// don't squeeze titles into a narrow column or truncate their metadata.
struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var alignment: VerticalAlignment = .center
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing.map { $0 / 2 }))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

extension DynamicTypeSize {
    /// Metadata lines get two lines instead of one at accessibility sizes.
    var metaLineLimit: Int { isAccessibilitySize ? 3 : 1 }
}

enum ProjectStyle {
    static let colors = ["#4F7DF3", "#22A06B", "#F59E0B", "#E5484D", "#8E4EC6", "#0EA5E9", "#EC4899", "#64748B"]
    static let icons = ["folder", "checklist", "globe", "hammer", "paintbrush", "chart.bar", "book",
                        "briefcase", "lightbulb", "person.2", "cart", "heart", "graduationcap", "airplane"]
}

// MARK: Small views

struct ProjectTag: View {
    let project: Project

    var body: some View {
        Label(project.name, systemImage: project.icon)
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(Color(hex: project.colorHex))
            .lineLimit(1)
    }
}

struct ProjectIcon: View {
    let project: Project
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: project.icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: project.colorHex), in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}

struct ProgressLine: View {
    let value: Double
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: value).tint(tint)
            Text(Fmt.percent(value))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36, alignment: .trailing)
        }
    }
}

/// "移到项目" submenu for tasks and meetings; a project is always optional.
struct ProjectChoiceMenu: View {
    let current: Project?
    let choose: (Project?) -> Void
    @Query(PlanQueries.openProjects()) private var projects: [Project]

    var body: some View {
        Menu("移到项目", systemImage: "folder") {
            Button("无项目") { choose(nil) }.disabled(current == nil)
            if !projects.isEmpty { Divider() }
            ForEach(projects) { project in
                Button(project.name) { choose(project) }.disabled(project.id == current?.id)
            }
        }
    }
}

struct EmptyRow: View {
    let text: String
    var body: some View { Text(text).foregroundStyle(.secondary) }
}

/// Toggle + DatePicker for an optional date.
struct OptionalDateRow: View {
    let title: String
    @Binding var date: Date?
    var includesTime = false

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { date != nil },
            set: { date = $0 ? (date ?? Calendar.current.startOfDay(for: .now)) : nil }
        ))
        if let current = date {
            DatePicker(
                title,
                selection: Binding(get: { current }, set: { date = $0 }),
                displayedComponents: includesTime ? [.date, .hourAndMinute] : [.date]
            )
        }
    }
}

extension View {
    /// Sensible sheet size on Mac; no-op on iPhone.
    func macSheetFrame(width: CGFloat = 460, height: CGFloat = 560) -> some View {
        #if os(macOS)
        frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
        #else
        self
        #endif
    }
}
