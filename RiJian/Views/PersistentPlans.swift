import SwiftUI

struct PersistentPlansView: View {
    @Environment(Session.self) private var app
    var body: some View {
        @Bindable var app = app
        let today = Days.key(app.today)
        let phases = Plan.Phase.allCases
        let groups = Dictionary(grouping: app.data.persistentPlans(tag: app.filter)) { $0.phase(today: today) }
        let plans = groups[app.persistentPhase] ?? []
        SubHeader("持久计划")
        VStack(spacing: 9) {
            Segments(
                labels: phases.map { "\($0.rawValue) \(groups[$0]?.count ?? 0)" },
                index: phases.firstIndex(of: app.persistentPhase) ?? 0
            ) {
                app.persistentPhase = phases[$0]
            }
            HStack {
                Text(Days.label(app.today, weekday: true)).font(.system(size: 13, weight: .medium))
                Spacer()
                Filter(id: $app.filter)
            }.padding(.horizontal, 3)
        }.padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 7)
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                if plans.isEmpty {
                    if app.filter != nil || app.persistentPhase != .active {
                        Empty(title: "没有匹配的持久计划", detail: "可以切换分组或标签查看其他计划。").padding(.top, 65)
                    } else {
                        example("hourglass", "截止倒计时", "为项目设定截止日期和时间，跟踪百分比或里程碑。到期后，未完成的计划会继续显示。", .deadline)
                        example("calendar.badge.checkmark", "每日打卡", "每天勾选一次，记录连续和累计天数。可以设置结束日期，也可以一直坚持下去。", .habit)
                    }
                } else {
                    ForEach([PlanKind.deadline, .habit], id: \.self) { kind in
                        let group = plans.filter { $0.kind == kind }
                        if !group.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(
                                    "\(kind.rawValue)　\(group.count)",
                                    systemImage: kind == .habit ? "repeat" : "hourglass"
                                )
                                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.quiet)
                                .padding(.leading, 4)
                                PlanGroup(plans: group, date: app.today)
                            }
                        }
                    }
                }
            }.padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 15)
        }
        Footer {
            Action("新建倒计时", "hourglass") { app.editPersistent(.deadline) }
            Spacer()
            Action("新建打卡", "plus", primary: true) { app.editPersistent(.habit) }
        }
    }
    private func example(_ icon: String, _ title: String, _ detail: String, _ kind: PlanKind) -> some View {
        Button {
            app.editPersistent(kind)
        } label: {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: icon).font(.system(size: 19)).foregroundStyle(Color.jade)
                    .frame(width: 40, height: 40).background(
                        Color.mintFill, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Caption(detail)
                }
                Image(systemName: "plus").foregroundStyle(Color.jade).padding(.top, 3)
            }.padding(17).card()
        }.buttonStyle(Press())
    }
}

struct PersistentRow: View {
    @Environment(Session.self) private var app
    let plan: Plan
    let date: Date
    private var checked: Bool { plan.isDone(on: date) }
    private var habit: Bool { plan.kind == .habit }
    private var canCheck: Bool { plan.canCheckIn(on: date, today: app.today) }
    private var phase: Plan.Phase { plan.phase(today: Days.key(app.today)) }

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            if habit {
                Image(systemName: "repeat").foregroundStyle(Color.jade).font(.system(size: 15, weight: .medium))
                    .frame(width: 28, height: 26)
            } else {
                Tick(done: plan.done) { app.toggle(plan) }.disabled(phase == .future)
            }
            Button {
                app.edit(plan)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(plan.title).lineLimit(1).font(.system(size: 14.5, weight: .medium))
                            .strikethrough(plan.done, color: .quiet).foregroundStyle(
                                plan.done ? Color.quiet : Color.ink)
                        Spacer(minLength: 0)
                        if let tag = app.data.labels(plan.tags).first {
                            TagChip(tag: tag).frame(maxWidth: 84, alignment: .trailing)
                        }
                    }.frame(height: 26)
                    if habit { habitSummary } else { deadlineSummary }
                }.fillLeft()
            }.buttonStyle(Press(hover: false)).help(plan.title)
            if habit && canCheck {
                Button {
                    app.checkIn(plan, on: date)
                } label: {
                    HStack(spacing: 4) {
                        if checked { Image(systemName: "checkmark") }
                        Text(checked ? "已打卡" : date == app.today ? "打卡" : "补卡")
                    }.font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(checked ? Color.jade : Color.white)
                        .frame(width: 68, height: 30)
                        .background(checked ? Color.mintFill : Color.action, in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(Press()).padding(.top, 7).padding(.leading, 4)
                    .help(Days.label(date) + (checked ? " 取消打卡" : " 打卡"))
            }
        }.padding(.leading, 9).padding(.trailing, 14).padding(.vertical, 10).pointer()
            .contextMenu {
                Button("编辑持久计划") { app.edit(plan) }
                Button("复制标题") { app.copy(plan.title) }
                Button("导出此计划…") {
                    let batch = ExportBatch(plan: plan)
                    app.exportFile(batch.document(in: app.data), name: batch.name)
                }
            }
    }
    private var habitSummary: some View {
        let streak = plan.currentStreak(on: date, today: app.today)
        return HStack(spacing: 6) {
            if phase == .future {
                Text(plan.day + " 开始")
            } else {
                Text(phase == .ended && !canCheck ? "已结束" : "每日打卡")
                Text("·")
                Text("连续 \(streak) 天")
                Text("·")
                Text("累计 \(plan.checkIns?.count ?? 0) 天")
            }
        }.lineLimit(1).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Color.quiet)
    }
    private var deadlineSummary: some View {
        VStack(alignment: .leading, spacing: 7) {
            TimelineView(.everyMinute) { context in
                let late = !plan.done && (plan.dueDate.map { $0 <= context.date } ?? false)
                HStack(spacing: 6) {
                    Image(systemName: "hourglass")
                    Text(phase == .future ? plan.day + " 开始" : plan.countdown(at: context.date)).fontWeight(
                        .medium)
                    Text("·").foregroundStyle(Color.quiet)
                    Text((plan.endDay ?? "") + (plan.minute.map { " " + Days.time($0) } ?? "") + " 截止")
                        .foregroundStyle(Color.quiet)
                }.foregroundStyle(late ? Color.pair(0xb54b30, 0xffaa91) : Color.jade)
            }
            if !plan.done && plan.mode != .check {
                HStack(spacing: 9) {
                    Track(progress: plan.progress).frame(maxWidth: 155)
                    Text("\(plan.progress)%").foregroundStyle(Color.jade)
                    if plan.mode == .milestones { Text("·  \(plan.stepCount)/\(plan.steps.count) 里程碑") }
                }.foregroundStyle(Color.quiet)
            }
        }.font(.system(size: 11.5)).monospacedDigit().lineLimit(1)
    }
}
