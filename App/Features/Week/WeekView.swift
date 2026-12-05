import PMCore
import SwiftData
import SwiftUI

struct WeekView: View {
    @Environment(\.focusStoppedAt) private var stoppedAt
    @Environment(AppRouter.self) private var router
    @Query(sort: \TaskItem.sortIndex) private var allTasks: [TaskItem]
    @Query(sort: \Meeting.startDate) private var allMeetings: [Meeting]
    @State private var anchor = Date.now
    @State private var showUnplanned = true

    private var calendar: Calendar { .current }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: .now)
        }
    }

    private func content(now: Date) -> some View {
        let days = PlanQueries.weekDays(containing: anchor)
        let plans = PlanQueries.week(
            days: days,
            tasks: allTasks.filter { $0.status != .cancelled },
            meetings: allMeetings,
            stoppedAt: stoppedAt
        )
        let unplanned = PlanQueries.sorted(allTasks.filter { $0.isOpen && $0.planDate == nil }, stoppedAt: stoppedAt)

        // Open on today (or the week's first day) instead of always starting at Monday.
        let scrollTarget = days.first { calendar.isDate($0, inSameDayAs: now) } ?? days.first
        return ScrollViewReader { proxy in
          List {
            ForEach(plans) { day in
                Section {
                    ForEach(day.meetings) { meeting in
                        NavigationLink(value: meeting) { MeetingRow(meeting: meeting) }
                    }
                    ForEach(day.tasks) { TaskRow(task: $0) }
                    if day.meetings.isEmpty && day.tasks.isEmpty {
                        EmptyRow(text: "无安排")
                    }
                } header: {
                    dayHeader(day, now: now).id(day.date)
                }
            }

            if !unplanned.isEmpty {
                Section {
                    if showUnplanned {
                        ForEach(unplanned) { TaskRow(task: $0) }
                    }
                } header: {
                    Button {
                        withAnimation { showUnplanned.toggle() }
                    } label: {
                        Label("待安排 \(unplanned.count)（右键/长按「安排到」某天）",
                              systemImage: showUnplanned ? "chevron.down" : "chevron.right")
                    }
                    .buttonStyle(.plain)
                }
            }
          }
          .task(id: days.first) {
              guard let scrollTarget else { return }
              try? await Task.sleep(for: .milliseconds(80))
              // Leave room for the translucent navigation bar above the header.
              proxy.scrollTo(scrollTarget, anchor: UnitPoint(x: 0.5, y: 0.12))
          }
        }
        .navigationTitle(title(days))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup {
                Button("上一周", systemImage: "chevron.left") { shift(-1) }
                Button("本周") { anchor = .now }
                    .disabled(days.first == PlanQueries.startOfWeek(containing: now, calendar: calendar))
                Button("下一周", systemImage: "chevron.right") { shift(1) }
            }
            ToolbarItem { AddMenu() }
        }
    }

    private func dayHeader(_ day: PlanQueries.DayPlan, now: Date) -> some View {
        let isToday = calendar.isDate(day.date, inSameDayAs: now)
        let isPast = day.date < calendar.startOfDay(for: now)
        return HStack {
            Text(Fmt.weekdayHeader(day.date))
                .foregroundStyle(isToday ? Color.accentColor : (isPast ? .secondary : .primary))
            if isToday {
                Text("今天")
                    .font(.caption2.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            Spacer()
            Button {
                router.newItem = .task(project: nil, date: day.date)
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("在这天添加任务")
        }
    }

    private func title(_ days: [Date]) -> String {
        guard let first = days.first, let last = days.last else { return "本周" }
        let f = Date.FormatStyle(locale: Fmt.zh).month(.defaultDigits).day()
        return "\(first.formatted(f)) – \(last.formatted(f))"
    }

    private func shift(_ weeks: Int) {
        anchor = calendar.date(byAdding: .weekOfYear, value: weeks, to: anchor) ?? anchor
    }
}
