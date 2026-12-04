import PMCore
import SwiftData
import SwiftUI

/// One-line natural-language entry, e.g. "明天下午3点 和张三沟通 #官网 !高".
/// Shows a live preview of how the text will be interpreted.
struct QuickAddField: View {
    @Environment(\.modelContext) private var context
    var placeholder = "快速添加：明天下午3点 和张三沟通 #项目 !高"
    /// Used when the text does not mention a project.
    var defaultProject: Project?
    /// Used when the text does not mention a date (e.g. today on the Today screen).
    var defaultDate: Date?

    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    private let parser = QuickEntryParser()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(commit)
                    .onChange(of: text) { error = nil }
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else if !trimmed.isEmpty {
                Text(preview).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var entry: QuickEntry {
        var entry = parser.parse(trimmed)
        if entry.date == nil, let defaultDate, entry.kind != .progressLog {
            entry.date = defaultDate
        }
        return entry
    }

    private var preview: String {
        let e = entry
        var parts: [String] = [kindTitle(e.kind)]
        if let date = e.date { parts.append(e.hasTime ? Fmt.dayTime(date) : Fmt.day(date)) }
        if let name = e.projectName { parts.append("#\(name)") }
        else if let defaultProject { parts.append("#\(defaultProject.name)") }
        if let p = e.priority { parts.append("优先级\(p.title)") }
        parts.append("「\(e.title)」")
        return "回车添加 → " + parts.joined(separator: " · ")
    }

    private func kindTitle(_ kind: QuickEntry.Kind) -> String {
        switch kind {
        case .task: "任务"
        case .meeting: "会议"
        case .progressLog: "进展"
        }
    }

    private func commit() {
        guard !trimmed.isEmpty else { return }
        do {
            try QuickEntryService.commit(entry, in: context, defaultProject: defaultProject)
            text = ""
            focused = true
        } catch QuickEntryError.projectRequired {
            error = "记录进展需要指定项目，例如：进展: 完成登录 #项目名"
        } catch QuickEntryError.emptyTitle {
            error = "请输入内容"
        } catch {
            self.error = error.localizedDescription
        }
    }
}
