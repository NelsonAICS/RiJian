import SwiftUI

struct NotesView: View {
    @Environment(Session.self) private var app
    var body: some View {
        @Bindable var app = app
        let notes = app.data.notes.filter { n in app.filter.map(n.tags.contains) ?? true }
            .sorted { a, b in a.pinned == b.pinned ? a.updated > b.updated : a.pinned }
        HStack {
            Text("全部笔记").font(.system(size: 21, weight: .bold))
            Text("\(notes.count)").font(.system(size: 12)).foregroundStyle(Color.quiet)
            Spacer()
            Filter(id: $app.filter)
        }.padding(.horizontal, 19).padding(.vertical, 10)
        if notes.isEmpty {
            Spacer()
            Empty(
                title: app.filter == nil ? "记下此刻的想法" : "没有匹配的笔记",
                detail: app.filter == nil ? "工作要点、阅读摘记，或一个刚想到的点子。" : "换个标签试试。")
            if app.filter != nil { Action("清除筛选") { app.filter = nil } }
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(notes) { n in
                        if notes.first?.id != n.id { Rule().padding(.horizontal, 14) }
                        Button {
                            app.editNote(n)
                        } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                HStack(spacing: 6) {
                                    if n.pinned {
                                        Image(systemName: "pin.fill").foregroundStyle(Color.jade).font(
                                            .system(size: 12))
                                    }
                                    Text(n.displayTitle).lineLimit(1).font(.system(size: 15, weight: .semibold))
                                }
                                Text(n.summary).lineLimit(1).font(.system(size: 13)).foregroundStyle(Color.quiet)
                                HStack(spacing: 6) {
                                    ForEach(app.data.labels(n.tags).prefix(2)) { t in TagChip(tag: t) }
                                    if n.tags.count > 2 { Text("+\(n.tags.count - 2)").font(.caption) }
                                    Spacer()
                                    Text(
                                        (Days.calendar.isDateInToday(n.updated) ? "今天" : Days.label(n.updated))
                                            + " " + Days.time(Days.minutes(n.updated))
                                    )
                                    .font(.system(size: 12)).foregroundStyle(Color.quiet).fixedSize()
                                }.frame(height: 22)
                            }.fillLeft().padding(14)
                        }.buttonStyle(Press())
                            .contextMenu {
                                Button(n.pinned ? "取消置顶" : "置顶笔记") {
                                    var updated = n
                                    updated.pinned.toggle()
                                    app.mutate { try $0.upsert(updated) }
                                }
                                Button("复制全文") { app.copy(n.title + "\n\n" + n.body) }
                                Button("导出 Markdown…") {
                                    let batch = ExportBatch(note: n)
                                    app.exportFile(batch.document(in: app.data), name: batch.name)
                                }
                            }
                    }
                }.card().padding(.horizontal, 18).padding(.vertical, 5)
            }
        }
        Footer {
            Action("导出 Markdown", "square.and.arrow.down") { app.push(.export) }
            Spacer()
            Action("新建笔记", "square.and.pencil", primary: true) { app.editNote() }
        }
    }
}

struct SearchView: View {
    @Environment(Session.self) private var app
    @FocusState private var focus: Bool
    @State private var text = ""
    var body: some View {
        @Bindable var app = app
        let q = app.query.normalized.trimmed
        let plans =
            app.scope == 2
            ? []
            : app.data.plans.filter { p in
                matches([p.title, p.memo] + p.steps.map(\.title), tags: p.tags, query: q)
            }.sorted { $0.updated > $1.updated }
        let notes =
            app.scope == 1
            ? []
            : app.data.notes.filter { n in
                matches([n.title, n.body], tags: n.tags, query: q)
            }.sorted { $0.updated > $1.updated }
        HStack {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
                TextField("搜索计划、笔记和标签", text: $text).textFieldStyle(.plain).focused($focus)
                if !text.isEmpty {
                    IconButton("xmark.circle.fill", "清空搜索") {
                        text = ""
                        focus = true
                    }
                }
            }.padding(.horizontal, 9).frame(height: 35).card(9)
                .overlay(
                    RoundedRectangle(cornerRadius: 9).strokeBorder(focus ? Color.jade : .clear, lineWidth: 1.35))
            Action("取消") { app.goBack() }
        }.bodyPadding()
        Segments(labels: ["全部", "计划", "笔记"], index: app.scope) { app.scope = $0 }.padding(.horizontal, 18)
        ScrollView {
            VStack(spacing: 10) {
                HStack {
                    Text("搜索结果  \(plans.count+notes.count)").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Filter(id: $app.searchTag)
                }
                if notes.isEmpty && plans.isEmpty {
                    Empty(title: "没有找到相关记录", detail: "换个关键词，或清除标签筛选。").padding(.top, 60)
                    Action("清除筛选") {
                        app.searchTag = nil
                        app.scope = 0
                        text = ""
                    }
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(plans) { p in
                            result(
                                p.title, p.scheduleDescription, p.kind == .daily ? "checklist" : "infinity", p.tags
                            ) { app.edit(p) }
                        }
                        ForEach(notes) { n in
                            result(n.displayTitle, "笔记　·　\(Days.key(n.updated))", "note.text", n.tags) {
                                app.editNote(n)
                            }
                        }
                    }.card()
                }
            }.bodyPadding()
        }
        .onAppear {
            text = app.query
            focus = true
        }
        .task(id: text) {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { app.query = text }
        }
    }
    func matches(_ values: [String], tags: [UUID], query: String) -> Bool {
        if let t = app.searchTag, !tags.contains(t) { return false }
        return query.isEmpty
            || (values + app.data.labels(tags).map(\.name)).contains { $0.normalized.contains(query) }
    }
    func result(_ title: String, _ meta: String, _ icon: String, _ ids: [UUID], action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon).foregroundStyle(Color.jade).frame(width: 36, height: 36).background(
                    Color.mintFill, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).lineLimit(1).fontWeight(.medium)
                    Text(meta).lineLimit(1).font(.system(size: 12)).foregroundStyle(Color.quiet)
                }
                Spacer()
                if let t = app.data.labels(ids).first { TagChip(tag: t) }
            }.padding(13)
        }.buttonStyle(Press())
    }
}

struct TagsView: View {
    @Environment(Session.self) private var app
    @State private var value = Tag(name: "", color: 0)
    @FocusState private var focus: Bool
    var body: some View {
        let exists = app.data.tag(value.id) != nil
        SubHeader("标签管理")
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text(exists ? "编辑标签" : "新建标签").fontWeight(.semibold).id("form")
                    VStack(spacing: 14) {
                        HStack(spacing: 9) {
                            Image(systemName: "tag").foregroundStyle(Color.quiet)
                            TextField("标签名称", text: $value.name).textFieldStyle(.plain).focused($focus).onSubmit {
                                save()
                            }
                            if exists { IconButton("xmark", "取消编辑") { reset() } }
                            Action(exists ? "保存" : "添加", primary: true) { save() }.disabled(
                                value.name.trimmed.isEmpty)
                        }
                        Rule()
                        HStack {
                            ForEach(Color.palette.indices, id: \.self) { i in
                                if i != 0 { Spacer() }
                                Button {
                                    value.color = i
                                } label: {
                                    Circle().fill(Color.palette[i]).frame(width: 24, height: 24)
                                        .overlay {
                                            if value.color == i {
                                                Image(systemName: "checkmark").font(
                                                    .system(size: 12, weight: .bold)
                                                ).foregroundStyle(.white)
                                            }
                                        }
                                        .padding(3).overlay(
                                            Circle().strokeBorder(
                                                i == value.color ? Color.palette[i] : .clear, lineWidth: 1.3))
                                }.buttonStyle(Press(hover: false)).accessibilityLabel(
                                    ["蓝色", "紫色", "绿色", "橙色", "红色", "湖蓝", "灰色", "粉色"][i])
                            }
                        }
                    }.padding(15).card()
                    Text("我的标签　\(app.data.tags.count)").font(.system(size: 13, weight: .semibold)).padding(.top, 5)
                    VStack(spacing: 0) {
                        ForEach(app.data.tags) { tag in
                            if app.data.tags.first?.id != tag.id { Rule() }
                            HStack {
                                TagChip(tag: tag)
                                Spacer()
                                let total =
                                    app.data.plans.filter { $0.tags.contains(tag.id) }.count
                                    + app.data.notes.filter { $0.tags.contains(tag.id) }.count
                                Text("\(total) 条记录").font(.system(size: 12)).foregroundStyle(Color.quiet)
                                IconButton("pencil", "编辑标签") {
                                    value = tag
                                    focus = true
                                    reader.scrollTo("form")
                                }
                                IconButton("trash", "删除标签") {
                                    if value.id == tag.id { reset() }
                                    app.deleteTag(tag)
                                }
                            }.frame(height: 46)
                        }
                    }.padding(.horizontal, 13).card()
                    Caption("计划与笔记共用标签。修改名称或颜色会同步更新，删除标签不会删除记录。")
                }.bodyPadding()
            }
        }
    }
    func reset() { value = Tag(name: "", color: 0) }
    func save() {
        let fresh = app.data.tag(value.id) == nil
        if app.mutate({ try $0.putTag(value) }) {
            if fresh && app.path.contains(.plan) {
                app.plan.tags.append(value.id)
                app.pop()
            } else if fresh && app.path.contains(.note) {
                app.note.tags.append(value.id)
                app.pop()
            } else {
                reset()
            }
            app.toast("标签已保存")
        }
    }
}

struct MonthGrid: View {
    @Environment(Session.self) private var app
    @Binding var date: Date
    @Binding var month: Date
    var body: some View {
        let days = Set(app.data.plans.filter { $0.kind == .daily }.map(\.day))
        let periods = app.data.persistentPlans()
        let today = Days.key(app.today)
        let start = Days.calendar.dateInterval(of: .month, for: month)!.start
        let first = Days.monday(start)
        VStack(spacing: 7) {
            HStack {
                IconButton("chevron.left", "上个月") {
                    month = Days.calendar.date(byAdding: .month, value: -1, to: start)!
                }
                Spacer()
                Text(
                    "\(String(Days.calendar.component(.year,from:month))) 年 \(Days.calendar.component(.month,from:month)) 月"
                )
                .font(.system(size: 16, weight: .semibold))
                Spacer()
                IconButton("chevron.right", "下个月") {
                    month = Days.calendar.date(byAdding: .month, value: 1, to: start)!
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 4) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { day in
                    Text(day).font(.system(size: 12)).foregroundStyle(Color.quiet).frame(height: 23)
                }
                ForEach(0..<42, id: \.self) { i in
                    let d = Days.add(i, to: first)
                    let selected = d == date
                    let key = Days.key(d)
                    let persistent = periods.contains { $0.overlaps(from: key, through: key, today: today) }
                    let present = Days.calendar.isDate(d, equalTo: month, toGranularity: .month)
                    Button {
                        date = d
                        month = d
                    } label: {
                        Text("\(Days.calendar.component(.day,from:d))")
                            .font(.system(size: 13, weight: d == app.today || selected ? .bold : .regular))
                            .foregroundStyle(
                                selected ? Color.white : (d == app.today ? Color.jade : Color.ink)
                            )
                            .frame(width: 32, height: 32).background(
                                selected ? Color.action : .clear, in: Circle()
                            )
                            .overlay(alignment: .bottom) {
                                if days.contains(key) || persistent {
                                    Circle().fill(
                                        selected ? Color.white : Color.jade.opacity(days.contains(key) ? 1 : 0.45)
                                    ).frame(
                                        width: 4, height: 4
                                    ).padding(.bottom, 2)
                                }
                            }.opacity(present ? 1 : 0.4)
                    }.buttonStyle(Press()).accessibilityLabel(Days.label(d, weekday: true))
                }
            }
        }.padding(13).card()
    }
}

struct CalendarView: View {
    @Environment(Session.self) private var app
    @State private var date = Days.start(.now)
    @State private var month = Days.start(.now)
    var body: some View {
        let plans = app.data.plans(on: date, today: app.today)
        SubHeader("选择日期") {
            Action("今天") {
                date = app.today
                month = date
            }
        }
        ScrollView {
            VStack(spacing: 13) {
                MonthGrid(date: $date, month: $month)
                HStack {
                    Text(Days.label(date, weekday: true)).fontWeight(.medium)
                    Spacer()
                    Text(plans.count > 2 ? "共 \(plans.count) 项，仅预览前两项" : "\(plans.count) 项计划").foregroundStyle(
                        Color.quiet)
                }.font(.system(size: 13))
                if !plans.isEmpty { PlanGroup(plans: Array(plans.prefix(2)), date: date) }
            }.bodyPadding()
        }
        Footer {
            Action("新建计划", "plus") {
                app.day = date
                app.filter = nil
                app.pop()
                app.tab = .plans
                app.edit()
            }
            Spacer()
            Action("查看这一天", primary: true) {
                app.day = date
                app.options.date = date
                app.filter = nil
                app.pop()
            }
        }.onAppear {
            date = app.day
            month = date
        }
    }
}

struct SettingsView: View {
    @Environment(Session.self) private var app
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
    var body: some View {
        @Bindable var app = app
        SubHeader("设置")
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("日笺").font(.system(size: 18, weight: .semibold))
                        Caption("菜单栏便签　\(version)")
                    }
                }
                Text("外观").fontWeight(.medium)
                Segments(
                    labels: Theme.allCases.map(\.rawValue), symbols: ["display", "sun.max", "moon"],
                    index: Theme.allCases.firstIndex(of: app.theme)!
                ) { app.theme = Theme.allCases[$0] }
                Text("使用偏好").fontWeight(.medium).padding(.top, 6)
                VStack(spacing: 0) {
                    Toggle(isOn: $app.pinDefault) { Label("展开时固定面板", systemImage: "pin") }.frame(height: 47)
                    Rule()
                    Toggle(isOn: $app.defaultNotes) { Label("生成报告时默认包含笔记", systemImage: "note.text") }.frame(
                        height: 47)
                    Rule()
                    link("管理标签", "tag", .tags)
                }.toggleStyle(JadeSwitch()).padding(.horizontal, 14).card()
                Text("本地数据").fontWeight(.medium).padding(.top, 4)
                link("导出 Markdown", "square.and.arrow.down", .export).padding(.horizontal, 14).card()
                Caption(
                    "已保存 \(app.data.plans.count) 项计划和 \(app.data.notes.count) 篇笔记。内容仅保存在这台 Mac 上。导出的文件包含明文，请妥善保管。")
            }.bodyPadding()
        }
        Footer {
            Action("退出日笺", "power") { NSApp.terminate(nil) }
            Spacer()
        }
    }
    func link(_ label: String, _ symbol: String, _ page: Page) -> some View {
        Button {
            app.push(page)
        } label: {
            HStack {
                Label(label, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
            }.frame(height: 46)
        }.buttonStyle(Press())
    }
}
