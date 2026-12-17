import SwiftUI

extension Color {
    fileprivate static let holiday = Color.pair(0xb44836, 0xffa68f)
    fileprivate static let workday = Color.pair(0x46659a, 0xa8c6ff)
}

struct MonthGrid: View {
    @Environment(Session.self) private var app
    @Binding var date: Date
    @Binding var month: Date

    var body: some View {
        let days = Set(app.data.plans.filter { $0.kind == .daily }.map(\.day))
        let periods = app.data.persistentPlans()
        let today = Days.key(app.today)
        let interval = Days.calendar.dateInterval(of: .month, for: month)!
        let first = Days.monday(interval.start)
        let weeks = (Days.distance(from: first, to: interval.end) + 6) / 7
        VStack(spacing: 6) {
            HStack {
                IconButton("chevron.left", "上个月") {
                    month = Days.calendar.date(byAdding: .month, value: -1, to: interval.start)!
                }
                Spacer()
                Text(
                    "\(String(Days.calendar.component(.year, from: month))) 年 \(Days.calendar.component(.month, from: month)) 月"
                )
                .font(.system(size: 16, weight: .semibold))
                Spacer()
                IconButton("chevron.right", "下个月") { month = interval.end }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 3) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { day in
                    Text(day).font(.system(size: 12)).foregroundStyle(Color.quiet).frame(height: 21)
                }
                ForEach(0..<(weeks * 7), id: \.self) { i in
                    let d = Days.add(i, to: first)
                    let key = Days.key(d)
                    let daily = days.contains(key)
                    let tracked = daily || periods.contains { $0.overlaps(from: key, through: key, today: today) }
                    DayCell(
                        day: d, selected: d == date, isToday: d == app.today,
                        present: d >= interval.start && d < interval.end, tracked: tracked, daily: daily
                    ) {
                        select(d)
                    }
                }
            }
            Rule().padding(.top, 2)
            detail(in: interval).padding(.horizontal, 3).frame(minHeight: 24)
        }.padding(11).card()
    }

    private func select(_ value: Date) {
        date = value
        month = value
    }

    @ViewBuilder private func detail(in interval: DateInterval) -> some View {
        let info = DayInfo(date)
        let monthKey = String(Days.key(interval.start).prefix(7))
        HStack(spacing: 5) {
            if !info.key.hasPrefix(monthKey) {
                let entries = HolidaySchedule.byDay.filter { $0.key.hasPrefix(monthKey) }
                let working = entries.values.filter(\.isWorkday).count
                Text("选择日期查看安排")
                Spacer()
                if HolidaySchedule.years.contains(String(monthKey.prefix(4))) {
                    Text("本月放假 \(entries.count - working) 天 · 补班 \(working) 天")
                } else {
                    Text("该年未收录调休安排")
                }
            } else {
                Text("农历" + info.lunarDate)
                if !info.names.isEmpty {
                    Text(info.names).foregroundStyle(Color.ink).fontWeight(.medium)
                }
                Spacer(minLength: 0)
                if let entry = info.schedule {
                    Text(entry.summary).foregroundStyle(entry.isWorkday ? Color.workday : .holiday)
                        .fontWeight(.medium)
                } else if !info.hasSchedule {
                    Text("该年未收录调休安排")
                } else if let next = info.nextHoliday {
                    let target = Days.read(next.start)
                    let remaining = Days.distance(from: date, to: target)
                    Button {
                        select(target)
                    } label: {
                        HStack(spacing: 4) {
                            Text("距\(next.name)假期 \(remaining) 天")
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        }.foregroundStyle(Color.jade).padding(.vertical, 4)
                    }.buttonStyle(Press()).help("选中 \(next.start) · \(next.name)假期首日")
                }
            }
        }.font(.system(size: 12)).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.85)
    }
}

private struct DayCell: View {
    let day: Date
    let selected: Bool
    let isToday: Bool
    let present: Bool
    let tracked: Bool
    let daily: Bool
    let select: () -> Void

    var body: some View {
        let info = DayInfo(day)
        let entry = info.schedule
        let hue: Color = entry?.isWorkday == true ? .workday : .holiday
        let text: Color = selected ? .white : isToday ? .jade : .ink
        let subtitle: Color =
            !info.festivals.isEmpty || info.term == "清明"
            ? .holiday : (info.term != nil || isToday ? .jade : .quiet)
        let hint = Days.label(day, weekday: true) + " · " + info.details
        Button(action: select) {
            VStack(spacing: 1) {
                Text("\(Days.calendar.component(.day, from: day))")
                    .font(.system(size: 14, weight: selected || isToday ? .bold : .medium))
                    .monospacedDigit().foregroundStyle(text)
                Text(info.label).font(.system(size: 10.5, weight: info.names.isEmpty ? .regular : .medium))
                    .foregroundStyle(selected ? .white : subtitle)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity).frame(height: 41)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Color.action : isToday ? .mintFill : .clear)
            }
            .overlay(alignment: .topTrailing) {
                if let entry {
                    Text(entry.mark).font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(selected ? .white : hue)
                        .padding(.top, 3).padding(.trailing, 2)
                }
            }
            .overlay(alignment: .topLeading) {
                if tracked {
                    Circle().fill(selected ? Color.white : Color.jade.opacity(daily ? 1 : 0.5))
                        .frame(width: 4.5, height: 4.5).padding(.top, 10).padding(.leading, 4)
                }
            }
            .opacity(present ? 1 : 0.44)
        }
        .buttonStyle(Press()).help(hint)
        .accessibilityLabel((isToday ? "今天，" : "") + hint + (tracked ? "，有计划" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
