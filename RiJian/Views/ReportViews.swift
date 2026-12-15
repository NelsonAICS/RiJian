import SwiftUI

struct ReportHome: View {
    @Environment(Session.self) private var app
    var body: some View {
        @Bindable var app = app
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("生成报告").font(.system(size: 21, weight: .bold))
                    Spacer()
                    Action(Days.label(app.day), "calendar") { app.push(.calendar) }
                }
                VStack(spacing: 0) {
                    template(.daily, "今天完成了什么，还有哪些计划在推进", "calendar.badge.checkmark", .jade)
                    Rule()
                    template(.weekly, "本周成果、进行中的事项和下周安排", "calendar", .pair(0x456fbd, 0x94bbf5))
                    Rule()
                    template(.project, "按标签汇总本周进度和已完成的里程碑", "flag", .pair(0xab6c12, 0xf0c281))
                }.padding(.horizontal, 14).card()
                Text("报告选项").font(.system(size: 13, weight: .semibold)).padding(.top, 5)
                VStack(spacing: 0) {
                    HStack {
                        Label("筛选标签", systemImage: "tag")
                        Spacer()
                        Filter(id: $app.options.tag)
                    }.frame(height: 46)
                    Rule()
                    Toggle(isOn: $app.options.notes) { Label("包含笔记", systemImage: "note.text") }
                        .toggleStyle(JadeSwitch()).frame(height: 46)
                }.padding(.horizontal, 14).card()
                Caption("只在本机整理已有记录。开启「包含笔记」后，会附上所选日期内最后修改的笔记标题和正文。")
            }.padding(.horizontal, 18).padding(.vertical, 9)
        }
        Footer {
            Action("导出原始记录", "square.and.arrow.down") { app.push(.export) }
            Spacer()
            Action("生成日报", "doc.text", primary: true) { create(.daily) }
        }
    }
    func create(_ style: Template) {
        var options = app.options
        options.style = style
        options.date = app.day
        app.generate(options)
    }
    func template(_ style: Template, _ detail: String, _ icon: String, _ color: Color) -> some View {
        Button {
            create(style)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 18)).foregroundStyle(color).frame(width: 38, height: 38)
                    .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 5) {
                    Text(style.rawValue).font(.system(size: 14, weight: .semibold))
                    Caption(detail)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(
                    Color.quiet)
            }.padding(.vertical, 14)
        }.buttonStyle(Press())
    }
}

struct ReportView: View {
    @Environment(Session.self) private var app
    var body: some View {
        @Bindable var app = app
        let opts = app.options
        SubHeader(app.recoveredReportName == nil ? "报告预览" : "已恢复的报告") {
            Action(app.editing ? "预览" : "编辑", app.editing ? "eye" : "square.and.pencil") { app.editing.toggle() }
        }
        VStack(spacing: 12) {
            if app.recoveredReportName == nil {
                HStack(spacing: 2) {
                    Segments(
                        labels: Template.allCases.map(\.short),
                        index: Template.allCases.firstIndex(of: opts.style)!
                    ) { i in
                        update { $0.style = Template.allCases[i] }
                    }.frame(width: 157)
                    Spacer()
                    IconButton("chevron.left", "上一周期") {
                        update { $0.date = Days.add(-opts.style.length, to: opts.date) }
                    }
                    Text(
                        opts.style == .daily
                            ? Days.label(opts.start, weekday: true)
                            : Days.label(opts.start) + " – " + Days.label(Days.add(-1, to: opts.end))
                    )
                    .font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                    IconButton("chevron.right", "下一周期") { update { $0.date = opts.end } }
                }
            }
            if app.editing {
                TextEditor(text: $app.reportText).scrollContentBackground(.hidden)
                    .font(.system(size: 13, design: .monospaced)).lineSpacing(4).padding(10).card()
            } else {
                ScrollView {
                    if app.reportText == app.report.markdown && app.recoveredReportName == nil {
                        structured
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(app.reportText.components(separatedBy: "\n").enumerated()), id: \.offset)
                            { _, line in
                                lineView(line)
                            }
                        }.fillLeft().textSelection(.enabled).padding(16)
                    }
                }.card().id(app.report.range + app.report.title)
            }
            if app.recoveredReportName == nil {
                HStack {
                    Filter(id: Binding(get: { app.options.tag }, set: { value in update { $0.tag = value } }))
                    Spacer()
                    Toggle(
                        "包含笔记",
                        isOn: Binding(get: { app.options.notes }, set: { value in update { $0.notes = value } })
                    )
                    .toggleStyle(JadeSwitch()).frame(width: 105).foregroundStyle(Color.quiet)
                }
            }
        }.bodyPadding()
        Footer {
            Action("复制全文", "doc.on.doc") { app.copy(app.reportText) }
            Spacer()
            Action("导出 Markdown", "square.and.arrow.down", primary: true) {
                app.exportFile(app.reportText, name: app.recoveredReportName ?? opts.filename)
            }.disabled(app.reportText.trimmed.isEmpty)
        }
    }
    func update(_ transform: (inout ReportOptions) -> Void) {
        var opts = app.options
        transform(&opts)
        if opts != app.options { app.generate(opts) }
    }
    @ViewBuilder func lineView(_ line: String) -> some View {
        if line.hasPrefix("# ") {
            Text(String(line.dropFirst(2))).font(.title3.bold())
        } else if line.hasPrefix("## ") {
            Text(String(line.dropFirst(3))).font(.headline).foregroundStyle(Color.jade)
        } else if line.isEmpty {
            Color.clear.frame(height: 3)
        } else {
            Text(line).font(.system(size: 13)).lineSpacing(3)
        }
    }
    var structured: some View {
        let report = app.report
        return VStack(alignment: .leading, spacing: 9) {
            Text(report.title).font(.system(size: 18, weight: .bold))
            Text("\(report.range)　·　共 \(report.total) 项计划，已完成 \(report.done) 项").font(.system(size: 12))
                .foregroundStyle(Color.quiet)
            Rule()
            ForEach(report.sections) { s in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Image(systemName: s.symbol).foregroundStyle(Color.jade).frame(width: 16)
                        Text(s.name).font(.system(size: 14, weight: .semibold))
                    }
                    if s.lines.isEmpty { Caption("暂无记录") }
                    ForEach(Array(s.lines.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text("–").foregroundStyle(Color.quiet)
                            Text(line).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                        }.font(.system(size: 13)).foregroundStyle(Color.ink.opacity(0.85))
                    }
                }.padding(.top, 1)
            }
        }.fillLeft().textSelection(.enabled).padding(16)
    }
}

struct ExportView: View {
    @Environment(Session.self) private var app
    @State private var start = Days.start(.now)
    @State private var end = Days.start(.now)
    @State private var preset = 0
    @State private var plans = true
    @State private var notes = true
    var body: some View {
        let batch = ExportBatch(data: app.data, from: start, through: end, plans: plans, notes: notes)
        SubHeader("导出 Markdown")
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Text("日期范围").fontWeight(.semibold)
                Segments(labels: ["今天", "本周", "自定义"], index: preset) { i in
                    preset = i
                    if i == 0 {
                        start = app.today
                        end = start
                    }
                    if i == 1 {
                        start = Days.monday(app.today)
                        end = Days.add(6, to: start)
                    }
                }
                VStack(spacing: 0) {
                    field("开始日期", date: $start)
                    Rule()
                    field("结束日期", date: $end)
                }.padding(.horizontal, 14).card()
                Text("导出内容").fontWeight(.semibold).padding(.top, 5)
                VStack(spacing: 0) {
                    Toggle(isOn: $plans) {
                        HStack {
                            Label("计划与里程碑", systemImage: "checklist")
                            Spacer()
                            Text("\(batch.plans.count) 项").foregroundStyle(Color.quiet)
                        }
                    }.frame(height: 46)
                    Rule()
                    Toggle(isOn: $notes) {
                        HStack {
                            Label("笔记全文", systemImage: "note.text")
                            Spacer()
                            Text("\(batch.notes.count) 篇").foregroundStyle(Color.quiet)
                        }
                    }.frame(height: 46)
                }.toggleStyle(JadeSwitch()).padding(.horizontal, 14).card()
                Text("文件预览").fontWeight(.semibold).padding(.top, 5)
                HStack(spacing: 12) {
                    Image(systemName: "doc.text").foregroundStyle(Color.jade).font(.system(size: 19))
                        .frame(width: 38, height: 38).background(
                            Color.mintFill, in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(batch.name).lineLimit(1).fontWeight(.medium)
                        Caption("Markdown 文档　·　UTF-8　·　\(batch.plans.count + batch.notes.count) 条记录")
                    }
                }.padding(15).card()
                Caption(
                    start > end
                        ? "结束日期不能早于开始日期。"
                        : batch.empty ? "当前没有可导出的记录，请调整范围或内容。" : "按计划日期和笔记修改日期筛选。保留进度、标签与笔记原文，合并为一个文件。")
            }.bodyPadding()
        }
        Footer {
            Action("取消") { app.goBack() }
            Spacer()
            Action("保存文件…", "square.and.arrow.down", primary: true) {
                app.exportFile(batch.document(in: app.data), name: batch.name)
            }.disabled(batch.empty || start > end || app.fileDialog)
        }.onAppear {
            start = app.day
            end = start
            preset = app.day == app.today ? 0 : 2
        }
    }
    func field(_ text: String, date: Binding<Date>) -> some View {
        HStack {
            Label(text, systemImage: "calendar")
            Spacer()
            DatePicker(
                text,
                selection: Binding(
                    get: { date.wrappedValue },
                    set: {
                        date.wrappedValue = Days.start($0)
                        preset = 2
                    }),
                displayedComponents: .date
            ).labelsHidden().datePickerStyle(.compact)
        }.frame(height: 46)
    }
}
