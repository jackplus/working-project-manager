import CloudKit
import CoreData
import Observation
import PMCore
import SwiftUI

/// Observes the iCloud account and SwiftData's CloudKit mirroring events.
///
/// SwiftData syncs through `NSPersistentCloudKitContainer` under the hood, which posts
/// `eventChangedNotification` for setup / import / export. There is no API to force a sync;
/// it runs on launch, on push notifications and after local saves.
@Observable
@MainActor
final class SyncMonitor {

    enum AccountState: Equatable {
        case disabled, checking, available, noAccount, restricted, temporarilyUnavailable
        case unknown(String)

        var title: String {
            switch self {
            case .disabled: "本次运行未开启同步"
            case .checking: "正在检查 iCloud 账户…"
            case .available: "iCloud 已登录"
            case .noAccount: "未登录 iCloud，数据仅保存在本机"
            case .restricted: "iCloud 受限（家长控制或设备管理）"
            case .temporarilyUnavailable: "iCloud 暂时不可用，请到系统设置中确认账户"
            case let .unknown(message): "无法确认 iCloud 状态：\(message)"
            }
        }

        var isProblem: Bool {
            switch self {
            case .available, .checking, .disabled: false
            default: true
            }
        }
    }

    enum Summary: Equatable {
        case off, waiting, idle, syncing, problem(String)

        var systemImage: String {
            switch self {
            case .off: "icloud.slash"
            case .waiting: "icloud"
            case .idle: "checkmark.icloud"
            case .syncing: "arrow.triangle.2.circlepath.icloud"
            case .problem: "exclamationmark.icloud"
            }
        }

        var title: String {
            switch self {
            case .off: "同步未开启"
            case .waiting: "等待同步"
            case .idle: "最近同步成功"
            case .syncing: "同步中…"
            case let .problem(message): message
            }
        }
    }

    struct SyncEvent: Identifiable, Equatable {
        var id: UUID
        var kind: String
        var start: Date
        var end: Date?
        var succeeded: Bool
        var error: String?
    }

    let isEnabled: Bool
    private(set) var account: AccountState
    private(set) var events: [SyncEvent] = []
    private(set) var lastSuccess: Date?
    private var latestFinishedByKind: [String: SyncEvent] = [:]

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(isEnabled: Bool) {
        self.isEnabled = isEnabled
        account = isEnabled ? .checking : .disabled
        guard isEnabled else { return }

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let info = SyncEvent(event)
            MainActor.assumeIsolated { self?.handle(info) }
        })
        observers.append(center.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.refreshAccount() }
            }
        })
        Task { await refreshAccount() }
    }

    var isSyncing: Bool { events.contains { $0.end == nil } }

    var summary: Summary {
        guard isEnabled else { return .off }
        if account.isProblem { return .problem(account.title) }
        if let failure = latestFinishedByKind.values.filter({ !$0.succeeded }).max(by: { $0.start < $1.start }) {
            return .problem(failure.error ?? "\(failure.kind)失败")
        }
        if isSyncing { return .syncing }
        return lastSuccess == nil ? .waiting : .idle
    }

    func refreshAccount() async {
        guard isEnabled else { return }
        do {
            let status = try await CKContainer(identifier: PMStore.cloudKitContainerID).accountStatus()
            account = switch status {
            case .available: .available
            case .noAccount: .noAccount
            case .restricted: .restricted
            case .temporarilyUnavailable: .temporarilyUnavailable
            default: .unknown("状态未知")
            }
        } catch {
            account = .unknown(Self.describe(error))
        }
    }

    private func handle(_ event: SyncEvent) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            events[index] = event
        } else {
            events.insert(event, at: 0)
            if events.count > 30 { events.removeLast(events.count - 30) }
        }
        guard let end = event.end else { return }
        if let previous = latestFinishedByKind[event.kind], previous.start > event.start { return }
        latestFinishedByKind[event.kind] = event
        if event.succeeded {
            if event.kind != "初始化" { lastSuccess = max(lastSuccess ?? .distantPast, end) }
            // Changes from other devices: let widgets show them.
            if event.kind == "下载" { WidgetRefresh.reloadAll() }
        }
    }

    /// Friendly Chinese text for common CloudKit failures (also unwraps Core Data's NSError wrapper).
    nonisolated static func describe(_ error: Error) -> String {
        let ns = error as NSError
        let ckError = (error as? CKError) ?? (ns.userInfo[NSUnderlyingErrorKey] as? CKError)
        guard let ckError else { return error.localizedDescription }
        switch ckError.code {
        case .notAuthenticated: return "未登录 iCloud，数据仅保存在本机"
        case .quotaExceeded: return "iCloud 存储空间已满，新的修改暂未上传"
        case .networkUnavailable, .networkFailure: return "网络不可用，恢复后会自动同步"
        case .accountTemporarilyUnavailable: return "iCloud 账户暂时不可用"
        case .zoneBusy, .requestRateLimited, .serviceUnavailable: return "iCloud 繁忙，稍后自动重试"
        case .badContainer, .missingEntitlement, .permissionFailure:
            return "iCloud 容器配置有误（\(ckError.code.rawValue)），请检查签名与 iCloud 权限"
        default: return ckError.localizedDescription
        }
    }
}

private extension SyncMonitor.SyncEvent {
    init(_ event: NSPersistentCloudKitContainer.Event) {
        let kind = switch event.type {
        case .setup: "初始化"
        case .import: "下载"
        case .export: "上传"
        @unknown default: "其他"
        }
        self.init(
            id: event.identifier,
            kind: kind,
            start: event.startDate,
            end: event.endDate,
            succeeded: event.succeeded,
            error: event.error.map(SyncMonitor.describe)
        )
    }
}

/// Toolbar button showing the sync state; opens the settings page.
struct SyncStatusButton: View {
    @Environment(SyncMonitor.self) private var sync
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #else
    @State private var showSettings = false
    #endif

    var body: some View {
        let summary = sync.summary
        Button {
            #if os(macOS)
            openSettings()
            #else
            showSettings = true
            #endif
        } label: {
            Label(summary.title, systemImage: summary.systemImage)
                .symbolEffect(.pulse, isActive: summary == .syncing)
                .foregroundStyle(isProblem(summary) ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
        }
        .help(summary.title)
        #if os(iOS)
        .sheet(isPresented: $showSettings) { SettingsView() }
        #endif
    }

    private func isProblem(_ summary: SyncMonitor.Summary) -> Bool {
        if case .problem = summary { return true }
        return false
    }
}
