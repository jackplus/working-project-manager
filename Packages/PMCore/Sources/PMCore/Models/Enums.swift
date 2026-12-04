import Foundation

// Enums are persisted as raw values (String / Int) so the schema stays
// CloudKit-friendly and new cases can be added without a migration.

public enum ProjectStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case planning, active, paused, done, archived
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .planning: "规划中"
        case .active: "进行中"
        case .paused: "暂停"
        case .done: "已完成"
        case .archived: "已归档"
        }
    }

    /// Statuses that show up in the default project list.
    public var isOpen: Bool { self == .planning || self == .active || self == .paused }
}

public enum TaskStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case todo, doing, done, cancelled
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .todo: "待办"
        case .doing: "进行中"
        case .done: "已完成"
        case .cancelled: "已取消"
        }
    }

    public var isOpen: Bool { self == .todo || self == .doing }
}

public enum MeetingStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case planned, held, cancelled
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .planned: "待进行"
        case .held: "已开"
        case .cancelled: "已取消"
        }
    }
}

public enum Priority: Int, Codable, CaseIterable, Sendable, Identifiable, Comparable {
    case low = 0, medium = 1, high = 2
    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .low: "低"
        case .medium: "中"
        case .high: "高"
        }
    }

    public static func < (lhs: Priority, rhs: Priority) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum ProgressMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Derived from task (or milestone) completion.
    case automatic
    /// Entered by hand via `Project.manualProgress`.
    case manual
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: "按任务自动计算"
        case .manual: "手动填写"
        }
    }
}
