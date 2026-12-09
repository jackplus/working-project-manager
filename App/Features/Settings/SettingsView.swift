import PMCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import KeyboardShortcuts
import Security
#endif

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(SyncMonitor.self) private var sync

    @State private var exportDocument: ExportDocument?
    @State private var exportError: String?
    @State private var showEvents = false
    #if DEBUG
    @State private var confirmSampleData = false
    #endif

    var body: some View {
        NavigationStack {
            Form {
                syncSection
                #if os(macOS)
                Section {
                    KeyboardShortcuts.Recorder("快速记录", name: .quickCapture)
                } header: {
                    Text("全局快捷键")
                } footer: {
                    Text("在任何应用里按下快捷键，弹出快速记录窗口。菜单栏图标里也能随时查看正在做的任务和下一个会议。")
                }
                #endif
                dataSection
                Section("关于") {
                    LabeledContent("版本", value: Self.version)
                    LabeledContent("iCloud 容器", value: PMStore.cloudKitContainerID)
                        .textSelection(.enabled)
                    // Xcode/development-signed builds talk to the CloudKit development database;
                    // TestFlight and App Store builds talk to production. The two never see each other's data.
                    LabeledContent("iCloud 环境", value: Self.cloudKitEnvironmentLabel)
                }
                #if DEBUG
                if !sync.isEnabled {
                    Section("调试") {
                        Button("加载示例数据…") { confirmSampleData = true }
                    }
                    .confirmationDialog("在调试数据库中加载示例数据？",
                                        isPresented: $confirmSampleData, titleVisibility: .visible) {
                        Button("加载示例数据") { SampleData.populate(context) }
                    }
                }
                #endif
            }
            .formStyle(.grouped)
            .navigationTitle("设置")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                #endif
            }
            .fileExporter(
                isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                document: exportDocument,
                contentType: exportDocument?.contentType ?? .json,
                defaultFilename: exportDocument?.filename
            ) { result in
                if case let .failure(error) = result { exportError = error.localizedDescription }
                exportDocument = nil
            }
            .task { await sync.refreshAccount() }
        }
        .macSheetFrame(width: 520, height: 600)
    }

    // MARK: Sync

    private var syncSection: some View {
        Section {
            Label(sync.account.title,
                  systemImage: sync.account == .available ? "icloud" : "icloud.slash")
                .foregroundStyle(sync.account.isProblem ? .orange : .primary)
            if sync.isEnabled {
                if !sync.account.isProblem {
                    LabeledContent("状态", value: sync.summary.title)
                }
                LabeledContent("上次成功同步") {
                    if let last = sync.lastSuccess {
                        Text(last, format: .relative(presentation: .named))
                    } else {
                        Text("本次启动后尚未完成").foregroundStyle(.secondary)
                    }
                }
                if !sync.events.isEmpty {
                    DisclosureGroup("同步记录（\(sync.events.count)）", isExpanded: $showEvents) {
                        ForEach(sync.events) { event in
                            HStack(alignment: .firstTextBaseline) {
                                Image(systemName: event.end == nil ? "clock"
                                      : (event.succeeded ? "checkmark.circle" : "xmark.circle"))
                                    .foregroundStyle(event.end == nil ? Color.secondary
                                                     : (event.succeeded ? Color.green : Color.red))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(event.kind) · \(Fmt.time(event.start))")
                                    if let error = event.error {
                                        Text(error).font(.caption).foregroundStyle(.red)
                                    }
                                }
                            }
                            .font(.callout)
                        }
                    }
                }
            }
        } header: {
            Text("iCloud 同步")
        } footer: {
            Text("数据保存在本机并自动同步到你的 iCloud 私有数据库，只有你能访问。离线时的修改会在联网后自动上传；同一 iCloud 账户下的 iPhone 和 Mac 会自动保持一致。")
        }
    }

    // MARK: Data & export

    private var dataSection: some View {
        Section {
            LabeledContent("项目", value: "\(count(Project.self))")
            LabeledContent("任务", value: "\(count(TaskItem.self))")
            LabeledContent("会议", value: "\(count(Meeting.self))")
            Button("导出 JSON 备份", systemImage: "square.and.arrow.up") { export(json: true) }
            Button("导出 Markdown 报告", systemImage: "doc.richtext") { export(json: false) }
            if let exportError {
                Text(exportError).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("数据")
        } footer: {
            Text("JSON 备份包含全部数据，可用于存档或迁移；Markdown 报告便于阅读和分享。")
        }
    }

    private func count<T: PersistentModel>(_ type: T.Type) -> Int {
        (try? context.fetchCount(FetchDescriptor<T>())) ?? 0
    }

    private func export(json: Bool) {
        exportError = nil
        let stamp = Date.now.formatted(.iso8601.year().month().day())
        do {
            if json {
                let data = try BackupService.jsonData(try BackupService.snapshot(in: context))
                exportDocument = ExportDocument(data: data, contentType: .json, filename: "workingPM-备份-\(stamp).json")
            } else {
                let text = try BackupService.markdown(in: context)
                exportDocument = ExportDocument(data: Data(text.utf8), contentType: ExportDocument.markdown,
                                                filename: "workingPM-报告-\(stamp).md")
            }
        } catch {
            exportError = "导出失败：\(error.localizedDescription)"
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    private static var cloudKitEnvironmentLabel: String {
        if let env = signedCloudKitEnvironment {
            return env == "Production" ? "正式" : "开发（Xcode 构建，与 TestFlight 版数据不互通）"
        }
        #if DEBUG
        return "开发（Xcode 构建，与 TestFlight 版数据不互通）"
        #else
        return "正式"
        #endif
    }

    private static var signedCloudKitEnvironment: String? {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        for key in ["com.apple.developer.icloud-container-environment", "com.apple.developer.aps-environment"] {
            if let value = SecTaskCopyValueForEntitlement(task, key as CFString, nil) as? String {
                return value.caseInsensitiveCompare("production") == .orderedSame ? "Production" : "Development"
            }
        }
        return nil
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<plist"),
              let end = text.range(of: "</plist>") else { return nil }
        let plistData = Data(text[start.lowerBound..<end.upperBound].utf8)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return nil }
        for key in ["com.apple.developer.icloud-container-environment", "aps-environment"] {
            if let value = entitlements[key] as? String {
                return value.caseInsensitiveCompare("production") == .orderedSame ? "Production" : "Development"
            }
        }
        return nil
        #endif
    }
}

/// In-memory file handed to `fileExporter`.
struct ExportDocument: FileDocument {
    static let markdown = UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
    static var readableContentTypes: [UTType] { [.json, markdown, .plainText] }

    var data: Data
    var contentType: UTType
    var filename: String

    init(data: Data, contentType: UTType, filename: String) {
        self.data = data
        self.contentType = contentType
        self.filename = filename
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        contentType = configuration.contentType
        filename = configuration.file.filename ?? "export"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
