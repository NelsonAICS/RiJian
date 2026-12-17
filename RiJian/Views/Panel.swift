import SwiftUI

struct PanelRoot: View {
    @Environment(Session.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var key: String { String(describing: app.page) + app.tab.rawValue }
    var body: some View {
        ZStack {
            Color.canvas
            VStack(spacing: 0) {
                switch app.page {
                case .home:
                    MainHeader()
                    switch app.tab {
                    case .plans: PlansView()
                    case .notes: NotesView()
                    case .reports: ReportHome()
                    }
                case .plan: PlanEditor().id(app.plan.id)
                case .note: NoteEditor().id(app.note.id)
                case .tags: TagsView()
                case .search: SearchView()
                case .settings: SettingsView()
                case .calendar: CalendarView()
                case .persistent: PersistentPlansView()
                case .move: MovePlansView()
                case .report: ReportView()
                case .export: ExportView()
                }
            }
            .id(key)
            .transition(.opacity)
            .disabled(app.question != nil || app.error != nil)
            .accessibilityHidden(app.question != nil || app.error != nil)
            if let text = app.status {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).lineLimit(2)
                        if let undo = app.undoAction {
                            Button("撤销") {
                                app.status = nil
                                app.undoAction = nil
                                undo()
                            }
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(rgb: 0x8df0db))
                            .buttonStyle(Press())
                        }
                    }.padding(.vertical, 9).padding(.horizontal, 15)
                        .background(Color(rgb: 0x203438).opacity(0.95), in: Capsule())
                        .shadow(color: .black.opacity(0.13), radius: 10, y: 4)
                        .padding(.horizontal, 20).padding(
                            .bottom, app.page == .home && app.tab == .plans ? 108 : 68)
                }.allowsHitTesting(app.undoAction != nil).transition(.opacity)
            }
            if app.question != nil || app.error != nil { Dialog() }
        }
        .font(.system(size: 14)).foregroundStyle(Color.ink)
        .tint(Color.action)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .environment(\.calendar, Days.calendar)
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: key)
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: app.status)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}
struct Dialog: View {
    @Environment(Session.self) private var app
    var body: some View {
        ZStack {
            Color.black.opacity(0.24).ignoresSafeArea().onTapGesture { app.goBack() }
            VStack(spacing: 12) {
                let failure = app.error != nil
                Image(
                    systemName: failure
                        ? "exclamationmark.triangle"
                        : (app.question?.dangerous == true ? "exclamationmark.circle" : "checkmark.circle")
                )
                .font(.system(size: 24)).foregroundStyle(failure ? Color.orange : Color.jade)
                .frame(width: 45, height: 45).background(Color.thin, in: RoundedRectangle(cornerRadius: 13))
                Text(failure ? "操作未完成" : (app.question?.title ?? "")).font(.system(size: 16, weight: .semibold))
                Text(app.error ?? app.question?.body ?? "").foregroundStyle(Color.quiet)
                    .font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if failure {
                        if let draft = app.draft {
                            Action("复制草稿", "doc.on.doc") {
                                app.copy(draft.text)
                                app.error = nil
                            }
                        }
                        Spacer()
                        Action("返回检查", primary: true) { app.error = nil }
                    } else if let q = app.question {
                        Action("取消") { app.question = nil }
                        Spacer()
                        Action(q.action, primary: true, danger: q.dangerous) {
                            app.question = nil
                            q.confirm()
                        }
                    }
                }.padding(.top, 5)
            }.multilineTextAlignment(.center).padding(23).frame(width: 308).card(19)
                .shadow(color: .black.opacity(0.14), radius: 18, y: 9)
        }
    }
}
struct MainHeader: View {
    @Environment(Session.self) private var app
    var body: some View {
        HStack(spacing: 3) {
            Segments(
                labels: MainTab.allCases.map(\.rawValue),
                symbols: ["checklist", "note.text", "chart.bar.doc.horizontal"],
                index: MainTab.allCases.firstIndex(of: app.tab) ?? 0
            ) { app.select(MainTab.allCases[$0]) }
            .frame(width: 251)
            Spacer()
            IconButton("magnifyingglass", "搜索  ⌘F") { app.beginSearch() }
            IconButton(app.pinned ? "pin.fill" : "pin", app.pinned ? "取消固定" : "固定面板", active: app.pinned) {
                app.pinned.toggle()
            }
            IconButton("gearshape", "设置") { app.push(.settings) }
        }.padding(.horizontal, 17).padding(.top, 15).padding(.bottom, 14)
    }
}

struct Banner: View {
    @Environment(Session.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    let done: Int
    let count: Int
    var title: String {
        if app.day == app.today { return "今天" }
        if app.day == Days.add(1, to: app.today) { return "明天" }
        if app.day == Days.add(-1, to: app.today) { return "昨天" }
        return "计划"
    }
    var body: some View {
        let scene = app.scene
        let bg = scene.backdrop
        let dark = scheme == .dark || scene == .night
        let text: Color = dark ? .white : .ink
        let info = DayInfo(app.day)
        Button {
            app.push(.calendar)
        } label: {
            ZStack(alignment: .leading) {
                bg
                GeometryReader { g in
                    Image(nsImage: Artwork.image(for: scene)).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.width / 1.6)
                        .scaleEffect(x: -1, y: 1).offset(y: -g.size.width * 0.148)
                        .opacity(scheme == .dark && scene != .night ? 0.78 : 1)
                        .id(scene).transition(.opacity)
                        .accessibilityHidden(true)
                }.clipped()
                LinearGradient(
                    stops: [
                        .init(color: bg, location: 0), .init(color: bg, location: 0.25),
                        .init(color: bg.opacity(0.84), location: 0.42),
                        .init(color: bg.opacity(0), location: 0.78),
                    ],
                    startPoint: .leading, endPoint: .trailing)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 9) {
                        Text(title).font(.system(size: 23, weight: .bold))
                        Text(Days.label(app.day, weekday: true)).font(.system(size: 13, weight: .medium))
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    }
                    HStack(spacing: 7) {
                        ZStack {
                            Circle().stroke(text.opacity(0.16), lineWidth: 2.6)
                            Circle().trim(from: 0, to: count == 0 ? 0 : CGFloat(done) / CGFloat(count))
                                .stroke(
                                    dark ? Color(rgb: 0x8fe5d2) : .jade,
                                    style: .init(lineWidth: 2.6, lineCap: .round)
                                ).rotationEffect(
                                    .degrees(-90))
                        }.frame(width: 13, height: 13)
                        Text(count == 0 ? "还没有计划" : "已完成 \(done) / \(count) 项").font(.system(size: 12.5))
                            .monospacedDigit()
                        if let badge = info.bannerLabel {
                            Text(badge).font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 6).padding(.vertical, 2.5)
                                .background(text.opacity(0.105), in: Capsule())
                        }
                    }
                }.foregroundStyle(text).padding(.leading, 18)
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.32), value: scene)
            .frame(height: 88).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.rule, lineWidth: 0.6))
        }.buttonStyle(Press(hover: false)).help("选择日期 · " + info.details)
    }
}
struct PlansView: View {
    @Environment(Session.self) private var app
    @FocusState private var focus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        @Bindable var app = app
        let items = app.data.plans(on: app.day, tag: app.filter, today: app.today)
        let todo = items.filter { !$0.isDone(on: app.day) }
        let finished = items.filter { $0.isDone(on: app.day) }
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    Banner(done: finished.count, count: items.count).id("top")
                    PlanShortcuts()
                    HStack(spacing: 7) {
                        if !items.isEmpty {
                            Text("待完成").font(.system(size: 13, weight: .semibold))
                            Text("\(todo.count)").font(.system(size: 12)).foregroundStyle(Color.quiet)
                            Divider().frame(height: 12)
                        }
                        Button {
                            app.persistentPhase = .active
                            app.push(.persistent)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "infinity")
                                Text("持久计划")
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.jade)
                                .padding(.horizontal, 3).frame(height: 28)
                        }.buttonStyle(Press()).help("管理截止倒计时和每日打卡")
                        Spacer(minLength: 0)
                        Filter(id: $app.filter)
                    }.padding(.horizontal, 3).frame(height: 42)
                    if !todo.isEmpty { PlanGroup(plans: todo, date: app.day) }
                    if !finished.isEmpty {
                        Button {
                            app.folded.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: app.folded ? "chevron.right" : "chevron.down").font(
                                    .system(size: 10, weight: .semibold))
                                Text("已完成").font(.system(size: 13, weight: .medium))
                                Text("\(finished.count)").font(.system(size: 12))
                            }.foregroundStyle(Color.quiet).padding(.horizontal, 5).frame(height: 32)
                        }.buttonStyle(Press()).fillLeft().frame(height: 42)
                        if !app.folded { PlanGroup(plans: finished, date: app.day) }
                    }
                    if items.isEmpty {
                        VStack(spacing: 15) {
                            Empty(
                                title: app.filter == nil ? "这一天，留给你安排" : "没有匹配的计划",
                                detail: app.filter == nil ? "在下方写下第一件想做的事。" : "试试其他标签。")
                            if app.filter == nil {
                                Action("先写一条笔记", "square.and.pencil") { app.editNote() }.padding(.horizontal, 6)
                                    .card(9)
                            } else {
                                Action("清除筛选") { app.filter = nil }
                            }
                        }.padding(.top, app.filter == nil ? 28 : 16)
                    }
                }.padding(.horizontal, 18).padding(.bottom, 13)
                    .animation(reduced ? nil : .snappy(duration: 0.23), value: finished.map(\.id))
                    .animation(reduced ? nil : .snappy(duration: 0.22), value: app.folded)
            }.scrollIndicators(.hidden)
                .onChange(of: app.focusSerial) { _, _ in
                    focus = true
                    reader.scrollTo("top", anchor: .top)
                }
        }
        VStack(spacing: 11) {
            HStack(spacing: 7) {
                Button {
                    app.edit()
                } label: {
                    Image(systemName: "plus.circle.fill").font(.system(size: 20, weight: .medium)).foregroundStyle(
                        Color.jade
                    )
                    .frame(width: 26, height: 30)
                }.buttonStyle(Press()).help("新建计划  ⌘N")
                TextField("添加计划…", text: $app.quick).textFieldStyle(.plain).font(.system(size: 14))
                    .focused($focus).onSubmit { app.addQuick() }.accessibilityLabel("添加计划")
                IconButton("slider.horizontal.3", "填写日期、标签和进度", color: .jade) { app.edit() }
                Divider().frame(height: 16)
                Button {
                    app.addQuick()
                } label: {
                    Image(systemName: "return").font(.system(size: 12)).foregroundStyle(Color.quiet)
                        .frame(width: 25, height: 20).overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.rule))
                }.buttonStyle(Press()).help("回车添加").disabled(app.quick.trimmed.isEmpty)
            }.padding(.horizontal, 10).frame(height: 44).card(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12).strokeBorder(
                        focus ? Color.jade.opacity(0.7) : .clear, lineWidth: 1.3))
            HStack {
                Action("导出 Markdown", "square.and.arrow.down") { app.push(.export) }
                Spacer()
                Action("生成日报", "doc.text", primary: true) {
                    app.generate(ReportOptions(date: app.day, tag: app.filter, notes: app.defaultNotes))
                }
            }
        }.padding(.horizontal, 18).padding(.bottom, 14).padding(.top, 4)
    }
}
struct PlanGroup: View {
    let plans: [Plan]
    let date: Date
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(plans) { p in
                if p.id != plans.first?.id { Rule().padding(.horizontal, 14) }
                if p.kind == .daily { PlanRow(plan: p) } else { PersistentRow(plan: p, date: date) }
            }
        }.card()
    }
}
struct PlanRow: View {
    @Environment(Session.self) private var app
    let plan: Plan
    var body: some View {
        let show = plan.mode != .check && !plan.done
        HStack(alignment: .top, spacing: 5) {
            Tick(done: plan.done) { app.toggle(plan) }
                .accessibilityLabel(plan.title + (plan.done ? "，取消完成" : "，标为完成"))
            Button {
                app.edit(plan)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(plan.title).lineLimit(1).strikethrough(plan.done, color: .quiet)
                            .font(.system(size: 14.5, weight: plan.done ? .regular : .medium))
                            .foregroundStyle(plan.done ? Color.quiet : Color.ink)
                        Spacer(minLength: 2)
                        if let minute = plan.minute {
                            HStack(spacing: 4) {
                                Image(systemName: "clock")
                                Text(Days.time(minute)).monospacedDigit()
                            }
                            .font(.system(size: 11.5)).foregroundStyle(Color.quiet).fixedSize()
                        }
                        if let tag = app.data.labels(plan.tags).first { TagChip(tag: tag).layoutPriority(1) }
                    }.frame(height: 28)
                    if show {
                        HStack(spacing: 10) {
                            Track(progress: plan.progress).frame(width: 135)
                            Text("\(plan.progress)%").foregroundStyle(Color.jade).monospacedDigit()
                            if plan.mode == .milestones {
                                Divider().frame(height: 11)
                                Image(systemName: "flag").padding(.trailing, -6)
                                Text("\(plan.stepCount)/\(plan.steps.count) 里程碑")
                            }
                        }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.quiet)
                    }
                }.fillLeft()
            }.buttonStyle(Press(hover: false)).help(plan.title)
        }
        .padding(.leading, 9).padding(.trailing, 14).padding(.vertical, plan.done ? 7.5 : 10)
        .pointer().contextMenu {
            Button("编辑计划") { app.edit(plan) }
            Button("复制标题") { app.copy(plan.title) }
            if plan.day != Days.key(app.today) {
                Button("移到今天") { app.move(plan, to: app.today) }
            }
            if plan.day != Days.key(Days.add(1, to: app.today)) {
                Button("移到明天") { app.move(plan, to: Days.add(1, to: app.today)) }
            }
            Button("移到指定日期…") { app.beginMove([plan]) }
            Divider()
            Button("导出此计划…") {
                let batch = ExportBatch(plan: plan)
                app.exportFile(batch.document(in: app.data), name: batch.name)
            }
        }
    }
}
