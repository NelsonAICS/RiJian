import SwiftUI

struct ScheduleEditor: View {
    @Environment(Session.self) private var app
    @State private var previousDeadline: String?
    @State private var habitEnd: String?
    @State private var savedChecks: Set<String> = []
    private var start: Date { Days.read(app.plan.day) }
    private var kind: PlanKind { app.plan.kind }
    private var defaultEnd: String { Days.key(Days.add(7, to: start)) }

    var body: some View {
        let kinds: [PlanKind] = app.isExisting ? [.daily, .deadline] : PlanKind.allCases
        if app.isExisting && kind == .habit {
            Label("每日打卡", systemImage: "repeat").font(.system(size: 13, weight: .semibold)).foregroundStyle(
                Color.jade)
        } else {
            Segments(labels: kinds.map(\.rawValue), index: kinds.firstIndex(of: kind) ?? 0) { index in
                change(to: kinds[index])
            }
        }
        if kind == .daily {
            DateLine()
        } else {
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: "calendar").foregroundStyle(Color.quiet)
                    Text("开始")
                    DatePicker(
                        "开始日期",
                        selection: Binding(
                            get: { start },
                            set: { date in
                                let key = Days.key(date)
                                app.plan.day = key
                                if let end = app.plan.endDay, key > end { app.plan.endDay = key }
                            }), displayedComponents: .date
                    ).labelsHidden().datePickerStyle(.compact)
                    Spacer(minLength: 0)
                    if kind == .habit {
                        Toggle(
                            "设置结束日",
                            isOn: Binding(
                                get: { app.plan.endDay != nil },
                                set: { enabled in
                                    if enabled {
                                        app.plan.endDay = max(
                                            app.plan.day, habitEnd ?? Days.key(Days.add(29, to: start)),
                                            app.plan.checkIns?.max() ?? app.plan.day)
                                    } else {
                                        habitEnd = app.plan.endDay
                                        app.plan.endDay = nil
                                    }
                                })
                        ).toggleStyle(JadeSwitch()).fixedSize()
                    } else {
                        TimelineView(.everyMinute) { context in
                            Text(app.plan.countdown(at: context.date)).fontWeight(.medium).foregroundStyle(
                                Color.jade)
                        }
                    }
                }.font(.system(size: 13)).padding(.horizontal, 13).frame(height: 43).card()
                if kind == .deadline {
                    DateLine()
                } else if let end = app.plan.endDay {
                    HStack(spacing: 7) {
                        Image(systemName: "flag").foregroundStyle(Color.quiet)
                        Text("结束")
                        DatePicker(
                            "结束日期",
                            selection: Binding(get: { Days.read(end) }, set: { app.plan.endDay = Days.key($0) }),
                            in: start..., displayedComponents: .date
                        ).labelsHidden().datePickerStyle(.compact)
                        Spacer()
                        Text("共 \(Days.distance(from: start, to: Days.read(end)) + 1) 天").foregroundStyle(
                            Color.quiet)
                    }.font(.system(size: 13)).padding(.horizontal, 13).frame(height: 43).card()
                }
            }
        }
    }

    private func change(to next: PlanKind) {
        guard next != kind else { return }
        if kind == .deadline { previousDeadline = app.plan.endDay }
        if kind == .habit {
            savedChecks = app.plan.checkIns ?? []
            habitEnd = app.plan.endDay
        }
        app.plan.checkIns = next == .habit ? savedChecks : nil
        switch next {
        case .daily: app.plan.endDay = nil
        case .habit: app.plan.endDay = habitEnd.map { max($0, app.plan.day) }
        case .deadline: app.plan.endDay = max(previousDeadline ?? defaultEnd, app.plan.day)
        }
    }
}

struct CheckInHistory: View {
    @Environment(Session.self) private var app
    @State private var week: Date?

    var body: some View {
        let plan = app.plan
        let start = Days.read(plan.day)
        let last = min(app.today, plan.endDay.map(Days.read) ?? app.today)
        let first = week ?? Days.monday(max(start, last))
        let streak = plan.currentStreak(on: last, today: app.today)
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("打卡记录").fontWeight(.semibold)
                Spacer()
                Text("连续 \(streak) 天　累计 \(plan.checkIns?.count ?? 0) 天").monospacedDigit().foregroundStyle(
                    Color.jade)
            }.font(.system(size: 13))
            VStack(spacing: 8) {
                HStack {
                    IconButton("chevron.left", "上一周") { week = Days.add(-7, to: first) }.disabled(first <= start)
                    Spacer()
                    Text(Days.label(first) + " – " + Days.label(Days.add(6, to: first)))
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    IconButton("chevron.right", "下一周") { week = Days.add(7, to: first) }.disabled(
                        Days.add(7, to: first) > last)
                }
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { index in
                        let date = Days.add(index, to: first)
                        let checked = plan.isDone(on: date)
                        let current = date == app.today
                        Button {
                            do { try app.plan.toggleCheckIn(on: date, today: app.today) } catch {
                                app.error = error.localizedDescription
                            }
                        } label: {
                            VStack(spacing: 7) {
                                Text(["一", "二", "三", "四", "五", "六", "日"][index]).foregroundStyle(Color.quiet)
                                ZStack {
                                    Circle().fill(checked ? Color.action : Color.thin)
                                    if checked {
                                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(
                                            Color.white)
                                    } else {
                                        Text("\(Days.calendar.component(.day, from: date))").foregroundStyle(
                                            current ? Color.jade : Color.ink)
                                    }
                                }.frame(width: 30, height: 30)
                                    .overlay(Circle().strokeBorder(current ? Color.jade : .clear, lineWidth: 1.3))
                            }.font(.system(size: 12)).frame(maxWidth: .infinity)
                        }.buttonStyle(Press(hover: false)).disabled(!plan.canCheckIn(on: date, today: app.today))
                            .accessibilityLabel(Days.key(date) + (checked ? " 已打卡" : " 未打卡"))
                            .help(Days.label(date) + (checked ? " 取消打卡" : " 打卡"))
                    }
                }
            }.padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 14).card()
            Caption(start > app.today ? "从开始日期起，每天可以打卡一次。" : "点击日期补卡或取消打卡，保存后生效。")
        }.onChange(of: plan.day) { week = nil }.onChange(of: plan.endDay) { week = nil }
    }
}
