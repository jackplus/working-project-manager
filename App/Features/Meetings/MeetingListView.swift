import PMCore
import SwiftData
import SwiftUI

struct MeetingListView: View {
    @Environment(AppRouter.self) private var router
    @Query(sort: \Meeting.startDate) private var meetings: [Meeting]
    @State private var showPast = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: .now)
        }
    }

    private func content(now: Date) -> some View {
        let upcoming = PlanQueries.liveMeetings(meetings, now: now)
        // Time has passed but not marked as held: prompt to write minutes.
        let needsNotes = meetings.filter { $0.status == .planned && $0.endDate <= now }.reversed()
        let past = meetings.filter { $0.status != .planned }.reversed()

        return Group {
            if meetings.isEmpty {
                ContentUnavailableView {
                    Label("还没有会议", systemImage: "person.2")
                } description: {
                    Text("记录下一次会议/沟通的时间、对象和议题，会后补充纪要并生成行动项。")
                } actions: {
                    Button("新建会议") { router.newItem = .meeting(project: nil, date: nil) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    if let next = upcoming.first {
                        Section("下一次") {
                            NavigationLink(value: next) { NextMeetingCard(meeting: next) }
                        }
                    }
                    if upcoming.count > 1 {
                        Section("即将进行") {
                            ForEach(upcoming.dropFirst()) { meeting in
                                NavigationLink(value: meeting) { MeetingRow(meeting: meeting) }
                            }
                        }
                    }
                    if !needsNotes.isEmpty {
                        Section {
                            ForEach(Array(needsNotes)) { meeting in
                                NavigationLink(value: meeting) { MeetingRow(meeting: meeting) }
                            }
                        } header: {
                            Label("待补纪要", systemImage: "square.and.pencil").foregroundStyle(.orange)
                        }
                    }
                    if !past.isEmpty {
                        Section {
                            if showPast {
                                ForEach(Array(past)) { meeting in
                                    NavigationLink(value: meeting) { MeetingRow(meeting: meeting) }
                                }
                            }
                        } header: {
                            Button {
                                withAnimation { showPast.toggle() }
                            } label: {
                                Label("历史会议 \(past.count)", systemImage: showPast ? "chevron.down" : "chevron.right")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle("会议")
        .toolbar {
            ToolbarItem {
                Button("新建会议", systemImage: "plus") { router.newItem = .meeting(project: nil, date: nil) }
            }
        }
    }
}

struct NextMeetingCard: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(meeting.title).font(.headline)
            Label("\(Fmt.dayTime(meeting.startDate)) – \(Fmt.time(meeting.endDate))", systemImage: "clock")
            if !meeting.participants.isEmpty {
                Label(meeting.participants, systemImage: "person.2")
            }
            if !meeting.location.isEmpty {
                Label(meeting.location, systemImage: "mappin.and.ellipse")
            }
            if let project = meeting.project { ProjectTag(project: project) }
            if !meeting.agenda.isEmpty {
                Text(meeting.agenda).font(.callout).foregroundStyle(.secondary).lineLimit(3)
            }
        }
        .font(.subheadline)
        .padding(.vertical, 4)
        .contextMenu {
            ProjectChoiceMenu(current: meeting.project) { MeetingService.setProject($0, for: meeting) }
        }
    }
}
