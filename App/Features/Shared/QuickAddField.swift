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
    /// Focus the field as soon as it appears (quick capture sheet / panel).
    var autoFocus = false
    /// Called after an entry was saved.
    var onCommit: ((QuickEntryResult) -> Void)?

    @State private var text = ""
    @State private var error: String?
    @State private var correctedEntry: QuickEntry?
    @State private var reviewing = false
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private let parser = QuickEntryParser()

    var body: some View {
        let entry = entry
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                TextField(typeSize.isAccessibilitySize ? "快速添加…" : placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(commit)
                    .onChange(of: text) {
                        error = nil
                        correctedEntry = nil
                    }
            }
            if let error = error ?? entry.invalidDate.map({ "无效日期：\($0)" }) {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            if !trimmed.isEmpty {
                HStack {
                    Text(preview(for: entry)).foregroundStyle(.secondary)
                    Button("修改", systemImage: "pencil") { reviewing = true }
                        .buttonStyle(.borderless)
                }
                .font(.caption)
            }
        }
        .task {
            guard autoFocus else { return }
            // Focusing during the first layout pass is ignored; wait for the window.
            try? await Task.sleep(for: .milliseconds(150))
            focused = true
        }
        .sheet(isPresented: $reviewing) {
            QuickEntryReview(entry: entry) {
                correctedEntry = $0
                error = nil
            }
        }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var entry: QuickEntry {
        if let correctedEntry { return correctedEntry }
        var entry = parser.parse(trimmed)
        if entry.date == nil, entry.invalidDate == nil, let defaultDate, entry.kind == .task {
            entry.date = defaultDate
        }
        return entry
    }

    private func preview(for e: QuickEntry) -> String {
        var parts: [String] = [e.kind.title]
        if e.kind == .meeting, e.invalidDate == nil {
            parts.append(Fmt.dayTime(QuickEntryService.meetingStart(for: e)))
        } else if let date = e.date {
            parts.append(e.hasTime ? Fmt.dayTime(date) : Fmt.day(date))
        }
        if let name = e.projectName { parts.append("#\(name)") }
        else if let defaultProject { parts.append("#\(defaultProject.name)") }
        if let p = e.priority { parts.append("优先级\(p.title)") }
        parts.append("「\(e.title)」")
        return "回车添加 → " + parts.joined(separator: " · ")
    }

    private func commit() {
        guard !trimmed.isEmpty else { return }
        do {
            let captureContext = ModelContext(context.container)
            defer { withExtendedLifetime(captureContext) {} }
            let result = try QuickEntryService.save(entry, in: captureContext, defaultProjectID: defaultProject?.id)
            WidgetRefresh.reloadAll()
            onCommit?(result)
            text = ""
            correctedEntry = nil
            focused = true
        } catch QuickEntryError.projectRequired {
            error = "记录进展需要指定项目，例如：进展: 完成登录 #项目名"
        } catch QuickEntryError.emptyTitle {
            error = "请输入内容"
        } catch let QuickEntryError.invalidDate(value) {
            error = "无效日期：\(value)。请修改后再添加。"
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct QuickEntryReview: View {
    @Environment(\.dismiss) private var dismiss
    @State var entry: QuickEntry
    let onApply: (QuickEntry) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("标题", text: $entry.title)
                Picker("类型", selection: $entry.kind) {
                    ForEach(QuickEntry.Kind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                if let invalidDate = entry.invalidDate {
                    Text("无效日期：\(invalidDate)").foregroundStyle(.red)
                    Button("清除无效日期") {
                        entry.date = nil
                        entry.hasTime = false
                        entry.invalidDate = nil
                    }
                }
                if entry.date != nil {
                    Toggle("指定时间", isOn: $entry.hasTime)
                }
                OptionalDateRow(title: "日期", date: $entry.date, includesTime: entry.hasTime)
                    .onChange(of: entry.date) {
                        if entry.date != nil { entry.invalidDate = nil }
                        else { entry.hasTime = false }
                    }
            }
            .formStyle(.grouped)
            .navigationTitle("修改快速添加")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        onApply(entry)
                        dismiss()
                    }
                    .disabled(entry.invalidDate != nil || entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .macSheetFrame(height: 360)
    }
}

private extension QuickEntry.Kind {
    var title: String {
        switch self {
        case .task: "任务"
        case .meeting: "会议"
        case .progressLog: "进展"
        }
    }
}
