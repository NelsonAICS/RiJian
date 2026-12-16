import AppKit
import SwiftUI

struct PlanEditor: View {
    @Environment(Session.self) private var app
    @FocusState private var titleFocus: Bool
    @FocusState private var focusedStep: UUID?
    var body: some View {
        @Bindable var app = app
        SubHeader(app.isExisting ? "计划详情" : "新建计划") {
            if app.isExisting { IconButton("trash", "删除计划", color: .red) { app.deleteCurrent() } }
        }
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("计划做什么？", text: $app.plan.title, axis: .vertical)
                            .font(.system(size: 18, weight: .semibold)).focused($titleFocus).lineLimit(1...4)
                        TextField("添加备注…", text: $app.plan.memo, axis: .vertical)
                            .font(.system(size: 13)).foregroundStyle(Color.quiet).lineLimit(1...5)
                    }.textFieldStyle(.plain).padding(14).card()
                    ScheduleEditor()
                    HStack {
                        Text("标签").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("管理与新建标签") { app.push(.tags) }.buttonStyle(Press()).foregroundStyle(Color.quiet)
                            .font(.system(size: 12))
                    }.padding(.top, 2)
                    TagSelect(addButton: false, ids: $app.plan.tags)
                    if app.plan.kind == .habit {
                        CheckInHistory()
                    } else {
                        progressControls(reader)
                    }
                }.bodyPadding()
            }
        }
        Footer {
            if app.isExisting {
                Action("导出此计划", "square.and.arrow.down") {
                    do {
                        let batch = ExportBatch(plan: try app.plan.validated())
                        app.exportFile(batch.document(in: app.data), name: batch.name)
                    } catch { app.error = error.localizedDescription }
                }
            }
            Spacer()
            Action(app.isExisting ? "保存更改" : "创建计划", primary: true) { app.saveEditor() }
                .disabled(app.plan.title.trimmed.isEmpty)
        }
        .onAppear { titleFocus = !app.isExisting && app.plan.title.isEmpty }
    }
    @ViewBuilder private func progressControls(_ reader: ScrollViewProxy) -> some View {
        Text("进度方式").font(.system(size: 13, weight: .semibold)).padding(.top, 3)
        Segments(
            labels: ProgressMode.allCases.map(\.rawValue),
            index: ProgressMode.allCases.firstIndex(of: app.plan.mode)!
        ) { i in
            let new = ProgressMode.allCases[i]
            guard new != app.plan.mode else { return }
            if app.plan.mode == .milestones
                && app.plan.steps.contains(where: { !$0.title.trimmed.isEmpty })
            {
                app.question = Question(
                    title: "切换进度方式？", body: "保存后将移除原有里程碑。", action: "切换", dangerous: true
                ) {
                    app.plan.changeMode(new)
                }
            } else {
                app.plan.changeMode(new)
                if new == .milestones { focusedStep = app.plan.steps.first?.id }
            }
        }
        switch app.plan.mode {
        case .check:
            HStack(spacing: 4) {
                Tick(done: app.plan.done) { app.plan.toggle() }
                Text("标为已完成").font(.system(size: 13))
                Spacer()
            }.padding(8).card()
        case .manual: manual
        case .milestones:
            Steps(focus: $focusedStep)
                .onChange(of: app.plan.steps.count) { _, _ in
                    if let id = app.plan.steps.last?.id { reader.scrollTo(id, anchor: .bottom) }
                }
        }
    }
    private var manual: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 8) {
                HStack {
                    Text("当前进度").font(.system(size: 14, weight: .medium))
                    Spacer()
                    TextField(
                        "0",
                        text: Binding(
                            get: { String(app.plan.manual) },
                            set: { value in
                                if value.isEmpty {
                                    app.plan.manual = 0
                                } else if let n = Int(value) {
                                    app.plan.manual = min(100, max(0, n))
                                }
                            })
                    ).textFieldStyle(.plain).frame(width: 48).multilineTextAlignment(.trailing)
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.jade)
                        .accessibilityLabel("进度百分比")
                    Text("%").foregroundStyle(Color.jade)
                }
                PercentTrack()
                HStack {
                    Text("0%")
                    Spacer()
                    Text("100%")
                }.font(.system(size: 12)).foregroundStyle(Color.quiet)
            }.padding(15).card()
            Caption("进度达到 100% 时，计划会自动标记为完成。")
        }
    }
}

struct DateLine: View {
    @Environment(Session.self) private var app
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "calendar").foregroundStyle(Color.quiet)
            let deadline = app.plan.kind == .deadline
            Text(deadline ? "截止" : "日期")
            DatePicker(
                deadline ? "截止日期" : "计划日期",
                selection: Binding(
                    get: { Days.read(app.plan.endDay ?? app.plan.day) },
                    set: { if deadline { app.plan.endDay = Days.key($0) } else { app.plan.day = Days.key($0) } }),
                in: (deadline ? Days.read(app.plan.day) : Date.distantPast)...,
                displayedComponents: .date
            ).labelsHidden().datePickerStyle(.compact)
            Spacer()
            Divider().frame(height: 16)
            Image(systemName: "clock").foregroundStyle(Color.quiet)
            if let m = app.plan.minute {
                DatePicker(
                    "时间",
                    selection: Binding(
                        get: {
                            Days.calendar.date(
                                byAdding: .minute, value: m, to: Days.start(Days.read("2024-01-15"))) ?? Date()
                        },
                        set: { app.plan.minute = Days.minutes($0) }), displayedComponents: .hourAndMinute
                )
                .labelsHidden().datePickerStyle(.compact)
                IconButton("xmark.circle.fill", "清除时间") { app.plan.minute = nil }
            } else {
                Button("添加时间") { app.plan.minute = Days.minutes(Date()) }.buttonStyle(Press()).foregroundStyle(
                    Color.quiet)
            }
        }.font(.system(size: 13)).padding(.horizontal, 13).frame(height: 43).card()
    }
}

struct Steps: View {
    @Environment(Session.self) private var app
    var focus: FocusState<UUID?>.Binding
    func add() {
        let value = Step()
        app.plan.steps.append(value)
        focus.wrappedValue = value.id
    }
    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("\(app.plan.stepCount) / \(app.plan.steps.count) 项")
                Track(progress: app.plan.progress)
                Text("\(app.plan.progress)%").foregroundStyle(Color.jade)
            }.monospacedDigit().font(.system(size: 13, weight: .semibold)).frame(height: 38).padding(
                .horizontal, 5)
            ForEach($app.plan.steps) { $step in
                Rule()
                HStack(spacing: 4) {
                    Tick(done: step.completed != nil) { step.toggle() }
                    TextField("里程碑名称", text: $step.title).textFieldStyle(.plain)
                        .foregroundStyle(step.completed == nil ? Color.ink : Color.quiet)
                        .strikethrough(step.completed != nil)
                        .focused(focus, equals: step.id).onSubmit {
                            if step.id == app.plan.steps.last?.id && !step.title.trimmed.isEmpty { add() }
                        }
                    Button {
                        let id = step.id
                        app.plan.steps.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 10)).frame(width: 25, height: 25)
                            .foregroundStyle(Color.quiet)
                    }.buttonStyle(Press()).help("移除里程碑")
                }.frame(height: 33).id(step.id)
            }
            Rule()
            Button(action: add) {
                Label("添加里程碑", systemImage: "plus").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.jade).padding(.horizontal, 6).frame(height: 35)
            }.buttonStyle(Press()).fillLeft()
        }.padding(.horizontal, 10).card()
    }
}

struct NoteEditor: View {
    @Environment(Session.self) private var app
    @FocusState private var titleFocus: Bool
    @State private var editor = EditorHandle()
    @State private var showTags = false
    var body: some View {
        @Bindable var app = app
        SubHeader(app.isExisting ? "编辑笔记" : "新建笔记") {
            IconButton(app.note.pinned ? "pin.fill" : "pin", "置顶", active: app.note.pinned) {
                app.note.pinned.toggle()
            }
            if app.isExisting { IconButton("trash", "删除笔记", color: .red) { app.deleteCurrent() } }
        }
        VStack(spacing: 11) {
            HStack(spacing: 7) {
                Text(Days.label(app.note.updated, weekday: true))
                Text(Days.time(Days.minutes(app.note.updated)))
                Spacer()
                Image(systemName: app.draftSaved ? "checkmark.circle" : "pencil")
                Text(app.draftSaved ? "草稿已保存" : (app.draft == nil && app.isExisting ? "已保存到本机" : "编辑中"))
            }.font(.system(size: 12)).foregroundStyle(Color.quiet)
            VStack(alignment: .leading, spacing: 10) {
                TextField("标题", text: $app.note.title, axis: .vertical).textFieldStyle(.plain)
                    .font(.system(size: 21, weight: .semibold)).lineLimit(1...3).focused($titleFocus)
                    .onSubmit { editor.focus() }
                if showTags {
                    ScrollView { TagSelect(ids: $app.note.tags) }.frame(maxHeight: 95)
                    Button("完成选择") { showTags = false }.buttonStyle(Press()).foregroundStyle(Color.jade)
                } else {
                    HStack {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(app.data.labels(app.note.tags)) { tag in
                                    Button {
                                        showTags = true
                                    } label: {
                                        TagChip(tag: tag)
                                    }.buttonStyle(Press())
                                }
                                Button {
                                    showTags = true
                                } label: {
                                    Label("标签", systemImage: "plus").font(.system(size: 12)).foregroundStyle(
                                        Color.quiet
                                    )
                                    .padding(.horizontal, 4).frame(height: 24)
                                }.buttonStyle(Press())
                            }
                        }.frame(height: 25)
                    }
                }
                ZStack(alignment: .topLeading) {
                    if app.note.body.isEmpty {
                        Text("写点什么…").foregroundStyle(Color.quiet.opacity(0.8)).padding(.top, 5)
                    }
                    NativeEditor(text: $app.note.body, cursor: $app.cursor, handle: editor)
                }.frame(minHeight: 70)
                Rule()
                HStack(spacing: 4) {
                    ForEach(Format.allCases, id: \.self) { f in
                        IconButton(f.symbol, f.rawValue) { editor.apply(f) }
                    }
                    Spacer()
                    Text("\(app.note.body.count) 字").font(.system(size: 11.5)).foregroundStyle(Color.quiet)
                }
            }.padding(.horizontal, 17).padding(.top, 17).padding(.bottom, 10).card()
        }.bodyPadding()
        Footer {
            Action("导出此笔记", "square.and.arrow.down") {
                let batch = ExportBatch(note: app.note)
                app.exportFile(batch.document(in: app.data), name: batch.name)
            }.disabled(app.note.body.trimmed.isEmpty && app.note.title.trimmed.isEmpty)
            Spacer()
            Action("完成", primary: true) { app.saveEditor() }
                .disabled(app.note.body.trimmed.isEmpty && app.note.title.trimmed.isEmpty)
        }
        .onAppear { titleFocus = app.note.title.isEmpty && app.note.body.isEmpty }
    }
}

enum Format: String, CaseIterable {
    case heading = "标题"
    case bold = "加粗"
    case italic = "斜体"
    case list = "列表"
    case task = "任务清单"
    case quote = "引用"
    var symbol: String {
        switch self {
        case .heading: return "textformat.size.larger"
        case .bold: return "bold"
        case .italic: return "italic"
        case .list: return "list.bullet"
        case .task: return "checklist"
        case .quote: return "text.quote"
        }
    }
    var marks: (String, String) {
        switch self {
        case .heading: return ("## ", "")
        case .bold: return ("**", "**")
        case .italic: return ("*", "*")
        case .list: return ("- ", "")
        case .task: return ("- [ ] ", "")
        case .quote: return ("> ", "")
        }
    }
}
@MainActor final class EditorHandle {
    weak var view: NSTextView?
    func focus() { if let view { view.window?.makeFirstResponder(view) } }
    func apply(_ format: Format) {
        guard let view else { return }
        focus()
        let r = view.selectedRange()
        let (left, right) = format.marks
        let raw = (view.string as NSString).substring(with: r)
        let body = right.isEmpty ? raw.replacingOccurrences(of: "\n", with: "\n" + left) : raw
        view.insertText(left + body + right, replacementRange: r)
        view.setSelectedRange(NSRange(location: r.location + left.utf16.count, length: body.utf16.count))
    }
}
struct NativeEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var cursor: Int
    let handle: EditorHandle
    class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeEditor
        init(_ parent: NativeEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let v = notification.object as? NSTextView, !v.hasMarkedText() else { return }
            parent.text = v.string
            parent.cursor = v.selectedRange().location
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let v = notification.object as? NSTextView, !v.hasMarkedText() else { return }
            if parent.cursor != v.selectedRange().location { parent.cursor = v.selectedRange().location }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let v = scroll.documentView as! NSTextView
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        v.drawsBackground = false
        v.isRichText = false
        v.allowsUndo = true
        v.isAutomaticQuoteSubstitutionEnabled = false
        v.isAutomaticDashSubstitutionEnabled = false
        v.isAutomaticTextReplacementEnabled = false
        v.isAutomaticLinkDetectionEnabled = false
        v.font = .systemFont(ofSize: 14.5)
        v.textColor = .labelColor
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 6
        v.defaultParagraphStyle = p
        v.textContainer?.lineFragmentPadding = 0
        v.textContainerInset = NSSize(width: 0, height: 5)
        v.string = text
        v.setSelectedRange(NSRange(location: min(cursor, text.utf16.count), length: 0))
        v.delegate = context.coordinator
        handle.view = v
        v.setAccessibilityLabel("笔记正文")
        DispatchQueue.main.async { v.scrollRangeToVisible(v.selectedRange()) }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let v = scroll.documentView as? NSTextView else { return }
        if !v.hasMarkedText(), v.string != text { v.string = text }
    }
}

struct PercentTrack: View {
    @Environment(Session.self) private var app
    @FocusState private var focused: Bool
    @State private var dragging = false
    var body: some View {
        GeometryReader { g in
            let length = max(g.size.width - 18, 1)
            let x = CGFloat(app.plan.manual) * length / 100
            ZStack(alignment: .leading) {
                Capsule().fill(Color.rule).frame(height: 6)
                Capsule().fill(Color.jade).frame(width: x + 9, height: 6)
                Circle().fill(Color.white)
                    .overlay(Circle().stroke(Color.quiet.opacity(0.25), lineWidth: 0.7))
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    .frame(width: 18, height: 18)
                    .scaleEffect(dragging ? 1.11 : 1)
                    .offset(x: x)
            }.frame(height: 24).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { item in
                        focused = true
                        dragging = true
                        app.plan.manual = max(0, min(100, Int(((item.location.x - 9) / length * 100).rounded())))
                    }.onEnded { _ in dragging = false })
        }.frame(height: 24).focusable().focused($focused)
            .onKeyPress(.leftArrow) {
                adjust(-1)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                adjust(1)
                return .handled
            }
            .accessibilityElement().accessibilityLabel("当前进度").accessibilityValue("\(app.plan.manual)%")
            .accessibilityAdjustableAction { change in adjust(change == .increment ? 1 : -1) }
    }
    func adjust(_ n: Int) { app.plan.manual = min(100, max(0, app.plan.manual + n)) }
}
