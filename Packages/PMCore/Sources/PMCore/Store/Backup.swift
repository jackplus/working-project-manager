import Foundation
import SwiftData

/// Plain, versioned copy of all user data. Used for JSON backups independent of iCloud.
public struct BackupSnapshot: Codable, Sendable, Equatable {
    public static let currentVersion = 2

    public var version: Int = Self.currentVersion
    public var exportedAt: Date
    public var projects: [ProjectRecord]
    public var milestones: [MilestoneRecord]
    public var tasks: [TaskRecord]
    public var meetings: [MeetingRecord]
    public var logs: [LogRecord]
    public var latestFocusStop: Date?

    public struct ProjectRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var summary: String
        public var status: String
        public var priority: Int
        public var colorHex: String
        public var icon: String
        public var startDate: Date?
        public var targetDate: Date?
        public var progressMode: String
        public var manualProgress: Double
        public var progress: Double
        public var createdAt: Date
        public var updatedAt: Date
        public var sortIndex: Double?
    }

    public struct MilestoneRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var projectID: UUID?
        public var title: String
        public var dueDate: Date?
        public var isDone: Bool
        public var createdAt: Date
        public var sortIndex: Double?
    }

    public struct TaskRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var projectID: UUID?
        public var milestoneID: UUID?
        public var meetingID: UUID?
        public var title: String
        public var notes: String
        public var status: String
        public var priority: Int
        public var scheduledDate: Date?
        public var dueDate: Date?
        public var completedAt: Date?
        public var isCurrent: Bool
        public var createdAt: Date
        public var updatedAt: Date
        /// Gregorian local calendar days encoded as YYYYMMDD.
        public var scheduledDay: Int?
        public var dueDay: Int?
        public var currentStartedAt: Date?
        public var sourceActionItemTitle: String?
        public var sortIndex: Double?
    }

    public struct MeetingRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var projectID: UUID?
        public var title: String
        public var startDate: Date
        public var durationMinutes: Int
        public var participants: String
        public var location: String
        public var agenda: String
        public var notes: String
        public var status: String
        public var createdAt: Date
        public var updatedAt: Date
    }

    public struct LogRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var projectID: UUID?
        public var date: Date
        public var content: String
        public var progressSnapshot: Double?
    }
}

public enum BackupService {

    public static func snapshot(in context: ModelContext, now: Date = Date()) throws -> BackupSnapshot {
        let projects = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.createdAt)]))
        let milestones = try context.fetch(FetchDescriptor<Milestone>(sortBy: [SortDescriptor(\.createdAt)]))
        let tasks = try context.fetch(FetchDescriptor<TaskItem>(sortBy: [SortDescriptor(\.createdAt)]))
        let meetings = try context.fetch(FetchDescriptor<Meeting>(sortBy: [SortDescriptor(\.startDate)]))
        let logs = try context.fetch(FetchDescriptor<ProgressLog>(sortBy: [SortDescriptor(\.date)]))

        return BackupSnapshot(
            exportedAt: now,
            projects: projects.map {
                .init(id: $0.id, name: $0.name, summary: $0.summary, status: $0.statusRaw,
                      priority: $0.priorityRaw, colorHex: $0.colorHex, icon: $0.icon,
                      startDate: $0.startDate, targetDate: $0.targetDate,
                      progressMode: $0.progressModeRaw, manualProgress: $0.manualProgress,
                      progress: $0.progress, createdAt: $0.createdAt, updatedAt: $0.updatedAt, sortIndex: $0.sortIndex)
            },
            milestones: milestones.map {
                .init(id: $0.id, projectID: $0.project?.id, title: $0.title, dueDate: $0.dueDate,
                      isDone: $0.isDone, createdAt: $0.createdAt, sortIndex: $0.sortIndex)
            },
            tasks: tasks.map {
                .init(id: $0.id, projectID: $0.project?.id, milestoneID: $0.milestone?.id,
                      meetingID: $0.sourceMeeting?.id, title: $0.title, notes: $0.notes,
                      status: $0.statusRaw, priority: $0.priorityRaw,
                      scheduledDate: $0.scheduledDate, dueDate: $0.dueDate,
                      completedAt: $0.completedAt, isCurrent: $0.isCurrent,
                      createdAt: $0.createdAt, updatedAt: $0.updatedAt, scheduledDay: $0.scheduledDay,
                      dueDay: $0.dueDay, currentStartedAt: $0.currentStartedAt,
                      sourceActionItemTitle: $0.sourceActionItemTitle, sortIndex: $0.sortIndex)
            },
            meetings: meetings.map {
                .init(id: $0.id, projectID: $0.project?.id, title: $0.title, startDate: $0.startDate,
                      durationMinutes: $0.durationMinutes, participants: $0.participants,
                      location: $0.location, agenda: $0.agenda, notes: $0.notes,
                      status: $0.statusRaw, createdAt: $0.createdAt, updatedAt: $0.updatedAt)
            },
            logs: logs.map {
                .init(id: $0.id, projectID: $0.project?.id, date: $0.date, content: $0.content,
                      progressSnapshot: $0.progressSnapshot)
            },
            latestFocusStop: try CurrentTaskService.stoppedAt(in: context)
        )
    }

    public static func jsonData(_ snapshot: BackupSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(date.ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return try encoder.encode(snapshot)
    }

    public static func decode(_ data: Data) throws -> BackupSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            let text = try value.decode(String.self)
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
                return date
            }
            return try Date(text, strategy: .iso8601)
        }
        return try decoder.decode(BackupSnapshot.self, from: data)
    }

    /// Human-readable status report: projects with milestones, open tasks and recent logs,
    /// upcoming meetings and unfiled tasks.
    public static func markdown(
        in context: ModelContext,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> String {
        let day = Date.FormatStyle(date: .numeric, time: .omitted, locale: Locale(identifier: "zh_CN"), calendar: calendar,
                                   timeZone: calendar.timeZone)
        let dayTime = Date.FormatStyle(date: .numeric, time: .shortened, locale: Locale(identifier: "zh_CN"),
                                       calendar: calendar, timeZone: calendar.timeZone)
        func oneLine(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: " ") }

        var out = "# working PM 导出\n\n导出时间：\(now.formatted(dayTime))\n"

        let projects = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex),
                                                                             SortDescriptor(\.createdAt)]))
        let stoppedAt = try CurrentTaskService.stoppedAt(in: context)
        let currentID = try CurrentTaskService.current(in: context)?.id
        out += "\n## 项目\n"
        if projects.isEmpty { out += "\n（无）\n" }
        for project in projects {
            out += "\n### \(project.name)（\(project.status.title) · \(Int((project.progress * 100).rounded()))%）\n\n"
            if !project.summary.isEmpty { out += "\(oneLine(project.summary))\n\n" }
            if let target = project.targetDate { out += "- 目标完成：\(target.formatted(day))\n" }

            let milestones = (project.milestones ?? []).sorted {
                ($0.dueDate ?? .distantFuture, $0.sortIndex) < ($1.dueDate ?? .distantFuture, $1.sortIndex)
            }
            if !milestones.isEmpty {
                out += "\n**里程碑**\n\n"
                for m in milestones {
                    let due = m.dueDate.map { "（\($0.formatted(day))）" } ?? ""
                    out += "- [\(m.isDone ? "x" : " ")] \(oneLine(m.title))\(due)\n"
                }
            }

            let open = PlanQueries.sorted((project.tasks ?? []).filter(\.isOpen), calendar: calendar, stoppedAt: stoppedAt)
            if !open.isEmpty {
                out += "\n**待办**\n\n"
                for t in open {
                    var meta: [String] = []
                    if t.id == currentID { meta.append("正在做") }
                    if t.priority == .high { meta.append("高优先级") }
                    if let d = t.planDate(in: calendar) { meta.append(d.formatted(day)) }
                    out += "- [ ] \(oneLine(t.title))\(meta.isEmpty ? "" : "（\(meta.joined(separator: "，"))）")\n"
                }
            }

            let logs = (project.logs ?? []).sorted { $0.date > $1.date }.prefix(5)
            if !logs.isEmpty {
                out += "\n**最近进展**\n\n"
                for log in logs { out += "- \(log.date.formatted(day))：\(oneLine(log.content))\n" }
            }
        }

        let meetings = PlanQueries.liveMeetings(try context.fetch(PlanQueries.plannedMeetings()), now: now)
        out += "\n## 即将进行的会议\n\n"
        if meetings.isEmpty { out += "（无）\n" }
        for m in meetings {
            var line = "- \(m.startDate.formatted(dayTime)) \(oneLine(m.title))"
            if !m.participants.isEmpty { line += "（\(oneLine(m.participants))）" }
            if let p = m.project { line += " #\(p.name)" }
            out += line + "\n"
        }

        let loose = PlanQueries.sorted(
            try context.fetch(PlanQueries.openTasks()).filter { $0.project == nil },
            calendar: calendar,
            stoppedAt: stoppedAt
        )
        out += "\n## 无项目待办\n\n"
        if loose.isEmpty { out += "（无）\n" }
        for t in loose {
            var meta: [String] = []
            if t.id == currentID { meta.append("正在做") }
            if t.priority == .high { meta.append("高优先级") }
            if let d = t.planDate(in: calendar) { meta.append(d.formatted(day)) }
            out += "- [ ] \(oneLine(t.title))\(meta.isEmpty ? "" : "（\(meta.joined(separator: "，"))）")\n"
        }
        return out
    }
}
