import SwiftUI

struct PlanShortcuts: View {
    @Environment(Session.self) private var app
    var body: some View {
        let isToday = app.day == app.today
        let source = isToday ? Days.add(-1, to: app.today) : app.day
        let plans = app.data.unfinishedDaily(on: source, tag: app.filter)
        if source < app.today && !plans.isEmpty {
            Button {
                app.beginMove(plans)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "calendar.badge.clock")
                    Text((isToday ? "昨天" : "当天") + "还有 \(plans.count) 项未完成")
                    Spacer()
                    Text("迁移计划").fontWeight(.semibold)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }.font(.system(size: 12.5)).foregroundStyle(Color.jade)
                    .padding(.horizontal, 12).frame(height: 35)
                    .background(Color.mintFill, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(Press()).padding(.top, 10)
        }
    }
}

struct MovePlansView: View {
    @Environment(Session.self) private var app
    @State private var selection = Set<UUID>()
    @State private var month = Date()

    var body: some View {
        @Bindable var app = app
        let plans = app.data.plans.filter { app.moveIDs.contains($0.id) }.sorted { $0.created > $1.created }
        let target = Days.key(app.moveTarget)
        let moving = plans.filter { selection.contains($0.id) && $0.day != target }
        SubHeader("迁移计划") {
            if plans.count > 1 {
                Action(selection.count == plans.count ? "取消全选" : "全选") {
                    selection = selection.count == plans.count ? [] : app.moveIDs
                }
            }
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("移到 \(target)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    Spacer()
                    Action("今天") { select(app.today) }
                    Action("明天") { select(Days.add(1, to: app.today)) }
                }
                MonthGrid(date: $app.moveTarget, month: $month)
                HStack {
                    Text("来自 " + (plans.first?.day ?? "")).fontWeight(.medium)
                    Spacer()
                    Text("已选 \(selection.count) / \(plans.count) 项").foregroundStyle(Color.quiet)
                }.font(.system(size: 12.5)).padding(.top, 2)
                VStack(spacing: 0) {
                    ForEach(plans) { p in
                        if p.id != plans.first?.id { Rule().padding(.horizontal, 12) }
                        Button {
                            if selection.remove(p.id) == nil { selection.insert(p.id) }
                        } label: {
                            HStack(spacing: 9) {
                                let active = selection.contains(p.id)
                                Image(systemName: active ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 16)).foregroundStyle(active ? Color.jade : Color.quiet)
                                Text(p.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                                Spacer(minLength: 0)
                                if let m = p.minute { Text(Days.time(m)).foregroundStyle(Color.quiet) }
                                if p.mode != .check { Text("\(p.progress)%").foregroundStyle(Color.jade) }
                            }.font(.system(size: 12)).monospacedDigit().padding(.horizontal, 13).frame(height: 40)
                        }.buttonStyle(Press()).accessibilityValue(selection.contains(p.id) ? "已选" : "未选")
                    }
                }.card()
            }.padding(.horizontal, 18).padding(.vertical, 9)
        }
        Footer {
            Text(plans.first?.day == target ? "请选择不同的日期" : "保留时间、备注、标签和进度")
                .font(.system(size: 12)).foregroundStyle(Color.quiet)
            Spacer()
            Action("迁移 \(moving.count) 项", "calendar.badge.plus", primary: true) {
                app.move(Set(moving.map(\.id)), to: app.moveTarget)
            }.disabled(moving.isEmpty)
        }.onAppear {
            selection = app.moveIDs
            month = app.moveTarget
        }
    }
    private func select(_ date: Date) {
        app.moveTarget = date
        month = date
    }
}
