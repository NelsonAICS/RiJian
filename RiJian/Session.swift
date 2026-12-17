import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum MainTab: String, CaseIterable {
    case plans = "计划"
    case notes = "笔记"
    case reports = "报告"
}
enum Page: Hashable { case home, plan, note, calendar, tags, search, report, export, settings, persistent, move }
enum Theme: String, CaseIterable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"
}

struct Question: Identifiable {
    var id = UUID()
    let title: String
    let body: String
    let action: String
    var dangerous = false
    let confirm: () -> Void
}

@MainActor @Observable final class Session {
    @ObservationIgnored let store: RecordStore
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSince: Date?
    @ObservationIgnored var hidePanel: () -> Void = {}
    @ObservationIgnored var pinAction: (Bool) -> Void = { _ in }
    @ObservationIgnored var colorAction: (Theme) -> Void = { _ in }
    @ObservationIgnored var suspendClose = false
    @ObservationIgnored private let prefs: UserDefaults

    private(set) var data: Library
    var tab: MainTab = .plans { didSet { prefs.set(tab.rawValue, forKey: "tab") } }
    var pinned = false { didSet { pinAction(pinned) } }
    var pinDefault = false {
        didSet {
            prefs.set(pinDefault, forKey: "pinned")
            pinned = pinDefault
        }
    }
    var defaultNotes = false {
        didSet {
            prefs.set(defaultNotes, forKey: "notes")
            options.notes = defaultNotes
        }
    }
    var theme: Theme = .system {
        didSet {
            prefs.set(theme.rawValue, forKey: "theme")
            colorAction(theme)
        }
    }
    var path: [Page] = []
    var page: Page { path.last ?? .home }
    var day = Days.start(Date())
    var today = Days.start(Date())
    private(set) var scene = LakeScene.at(.now)
    var filter: UUID?
    var query = ""
    var scope = 0
    var searchTag: UUID?
    var folded = false
    var persistentPhase = Plan.Phase.active
    var moveIDs = Set<UUID>()
    var moveTarget = Days.start(Date())
    var plan = Plan() { didSet { edited() } }
    var note = Note() { didSet { edited() } }
    var cursor = 0
    var quick = "" { didSet { schedule() } }
    var originalPlan = Plan()
    var originalNote = Note()
    var options = ReportOptions()
    var report = Report(title: "", range: "", total: 0, done: 0, sections: [], markdown: "")
    var reportText = "" { didSet { edited() } }
    var editing = false
    var recoveredReportName: String?
    var question: Question?
    var error: String?
    var status: String?
    var undoAction: (() -> Void)?
    var draftSaved = false
    var focusSerial = 0
    var fileDialog = false
    private var suppressEdits = false

    init(_ store: RecordStore, prefs: UserDefaults = .standard) {
        self.store = store
        self.prefs = prefs
        self.data = store.library
        suppressEdits = true
        tab = MainTab(rawValue: prefs.string(forKey: "tab") ?? "") ?? .plans
        pinDefault = prefs.bool(forKey: "pinned")
        pinned = pinDefault
        defaultNotes = prefs.bool(forKey: "notes")
        options.notes = defaultNotes
        theme = Theme(rawValue: prefs.string(forKey: "theme") ?? "") ?? .system
        quick = data.quick
        if let key = prefs.string(forKey: "quickDay"), !quick.isEmpty { day = Days.read(key) }
        if let draft = data.draft {
            switch draft {
            case .plan(let p):
                originalPlan = data.plans.first { $0.id == p.id } ?? Plan(id: p.id)
                plan = p
                tab = .plans
                if p.kind == .daily { day = Days.read(p.day) }
                path = p.kind == .daily ? [.plan] : [.persistent, .plan]
            case .note(let n, let selection):
                originalNote = data.notes.first { $0.id == n.id } ?? Note(id: n.id)
                note = n
                cursor = selection
                tab = .notes
                path = [.note]
            case .report(let filename, let text):
                recoveredReportName = filename
                reportText = text
                editing = true
                tab = .reports
                path = [.report]
            }
            draftSaved = true
            status = "已恢复上次编辑的草稿"
        }
        suppressEdits = false
    }
    var isExisting: Bool {
        switch page {
        case .plan: return data.plans.contains { $0.id == plan.id }
        case .note: return data.notes.contains { $0.id == note.id }
        default: return false
        }
    }
    var draft: Draft? {
        if path.contains(.plan), plan != originalPlan { return .plan(plan) }
        if path.contains(.note), note != originalNote { return .note(note, cursor) }
        if path.contains(.report), reportText != report.markdown || recoveredReportName != nil {
            return .report(recoveredReportName ?? options.filename, reportText)
        }
        return nil
    }
    func toast(_ text: String, undo: (() -> Void)? = nil) {
        undoAction = undo
        toastTask?.cancel()
        status = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2 : 4))
            if !Task.isCancelled {
                self.status = nil
                self.undoAction = nil
            }
        }
    }
    func refreshDay(at instant: Date = .now) {
        let currentScene = LakeScene.at(instant)
        if currentScene != scene { scene = currentScene }
        let now = Days.start(instant)
        if day == today && quick.isEmpty { day = now }
        today = now
    }
    func push(_ page: Page) {
        status = nil
        undoAction = nil
        path.append(page)
    }
    func pop() { if !path.isEmpty { path.removeLast() } }
    func goBack() {
        if error != nil {
            error = nil
            return
        }
        if question != nil {
            question = nil
            return
        }
        if [.plan, .note, .report].contains(page) {
            if draft != nil {
                question = Question(title: "放弃这次编辑？", body: "未提交的内容将被移除。", action: "放弃更改", dangerous: true) {
                    self.finishEditor()
                }
            } else {
                finishEditor()
            }
        } else if path.isEmpty {
            hidePanel()
        } else {
            pop()
        }
    }
    func select(_ newTab: MainTab) {
        if tab != newTab { filter = nil }
        tab = newTab
        options = ReportOptions(date: day, notes: defaultNotes)
    }
    func beginSearch() {
        query = ""
        scope = 0
        searchTag = filter
        push(.search)
    }
    func edit(_ value: Plan? = nil) {
        let p = value ?? Plan(title: quick, day: Days.key(day), tags: filter.map { [$0] } ?? [])
        originalPlan = p
        plan = p
        draftSaved = false
        push(.plan)
    }
    func editPersistent(_ kind: PlanKind) {
        let start = page == .persistent ? today : day
        let p = Plan(
            title: quick, day: Days.key(start), tags: filter.map { [$0] } ?? [],
            endDay: kind == .deadline ? Days.key(Days.add(7, to: start)) : nil,
            checkIns: kind == .habit ? [] : nil)
        edit(p)
    }
    func editNote(_ value: Note? = nil) {
        let n = value ?? Note(tags: filter.map { [$0] } ?? [])
        originalNote = n
        note = n
        cursor = n.body.utf16.count
        draftSaved = false
        push(.note)
    }
    func newRecord() {
        if page == .persistent {
            editPersistent(.deadline)
            return
        }
        guard page == .home else { return }
        if tab == .notes { editNote() } else { edit() }
    }
    private func edited() {
        if !suppressEdits && !path.isEmpty {
            draftSaved = false
            schedule()
        }
    }
    private func schedule() {
        guard !suppressEdits else { return }
        timer?.cancel()
        if pendingSince == nil { pendingSince = .now }
        let delay = max(0, min(0.50, 5 + (pendingSince?.timeIntervalSinceNow ?? 0)))
        timer = Task {
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self.flush() }
        }
    }
    @discardableResult func flush() -> Bool {
        timer?.cancel()
        pendingSince = nil
        let next = draft
        guard data.draft != next || data.quick != quick else { return true }
        prefs.set(Days.key(day), forKey: "quickDay")
        let ok = mutate {
            $0.draft = next
            $0.quick = quick
        }
        draftSaved = ok && next != nil
        return ok
    }
    @discardableResult func mutate(_ action: (inout Library) throws -> Void) -> Bool {
        do {
            var copy = data
            try action(&copy)
            try store.save(copy)
            data = copy
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
    func addQuick() {
        guard !quick.trimmed.isEmpty else { return }
        let p = Plan(title: quick, day: Days.key(day), tags: filter.map { [$0] } ?? [])
        if mutate({
            try $0.upsert(p)
            $0.quick = ""
        }) {
            quick = ""
            focusSerial += 1
        }
    }
    func beginMove(_ plans: [Plan]) {
        let candidates = plans.filter { $0.kind == .daily }
        guard let first = candidates.first else { return }
        moveIDs = Set(candidates.map(\.id))
        moveTarget = first.day == Days.key(today) ? Days.add(1, to: today) : today
        push(.move)
    }
    func move(_ p: Plan, to date: Date) {
        move([p.id], to: date)
    }
    func move(_ ids: Set<UUID>, to date: Date) {
        let target = Days.key(date)
        let originals = data.plans.filter { ids.contains($0.id) && $0.kind == .daily && $0.day != target }
        guard !originals.isEmpty else { return }
        guard
            mutate({ library in
                for var plan in originals {
                    plan.day = target
                    try library.upsert(plan)
                }
            })
        else { return }
        let source = day
        let follow = page == .move && quick.isEmpty && path.count == 1
        if page == .move { pop() }
        if follow { day = Days.start(date) }
        toast("已将 \(originals.count) 项移到 " + Days.label(date)) { [weak self] in
            guard let self else { return }
            if self.mutate({ library in
                for old in originals {
                    guard var current = library.plans.first(where: { $0.id == old.id }),
                        current.kind == .daily, current.day == target
                    else { continue }
                    current.day = old.day
                    try library.upsert(current)
                }
            }) {
                if follow && self.quick.isEmpty && Days.key(self.day) == target { self.day = source }
                self.toast("已撤销移动")
            }
        }
    }
    func checkIn(_ p: Plan, on date: Date) {
        guard var current = data.plans.first(where: { $0.id == p.id }) else { return }
        let checked = current.isDone(on: date)
        guard
            mutate({ library in
                try current.toggleCheckIn(on: date, today: today)
                try library.upsert(current)
            })
        else { return }
        toast(Days.label(date) + (checked ? " 已取消打卡" : " 打卡成功")) { [weak self] in
            guard let self, var latest = self.data.plans.first(where: { $0.id == p.id }),
                latest.isDone(on: date) != checked
            else { return }
            if self.mutate({ library in
                try latest.toggleCheckIn(on: date, today: self.today)
                try library.upsert(latest)
            }) {
                self.toast("已撤销")
            }
        }
    }
    func toggle(_ p: Plan) {
        guard p.kind != .habit else {
            checkIn(p, on: day)
            return
        }
        let save = {
            var value = p
            value.toggle()
            if self.mutate({ try $0.upsert(value) }) {
                if value.done {
                    let saved = self.data.plans.first { $0.id == p.id }
                    self.toast(
                        "已完成「\(String(value.title.prefix(15)))」",
                        undo: { [weak self] in
                            guard let self, self.data.plans.first(where: { $0.id == p.id }) == saved else {
                                return
                            }
                            if self.mutate({ try $0.upsert(p) }) { self.toast("已恢复原进度") }
                        })
                } else {
                    self.status = nil
                    self.undoAction = nil
                }
            }
        }
        if p.mode == .milestones && !p.done {
            question = Question(
                title: "完成全部里程碑？", body: "剩下的 \(p.steps.count - p.stepCount) 个步骤也会标为完成。", action: "全部完成",
                confirm: save)
        } else {
            save()
        }
    }
    func saveEditor() {
        guard [.plan, .note].contains(page) else { return }
        let isPlan = page == .plan
        let creating = !isExisting
        if mutate({ l in
            if isPlan {
                try l.upsert(plan)
                if creating { l.quick = "" }
            } else {
                try l.upsert(note)
            }
            l.draft = nil
        }) {
            if isPlan {
                if plan.kind == .daily {
                    day = Days.read(plan.day)
                    if path == [.persistent, .plan] { path.removeFirst() }
                } else if let saved = data.plans.first(where: { $0.id == plan.id }) {
                    persistentPhase = saved.phase(today: Days.key(today))
                    if path == [.plan],
                        !saved.overlaps(from: Days.key(day), through: Days.key(day), today: Days.key(today))
                    {
                        path.insert(.persistent, at: 0)
                    }
                }
                if creating { quick = "" }
                if let filter, !plan.tags.contains(filter) { self.filter = nil }
                if plan.done { folded = false }
            } else {
                if let filter, !note.tags.contains(filter) { self.filter = nil }
                if creating && path.count == 1 { tab = .notes }
            }
            endEditing()
            toast(isPlan ? "计划已保存" : "笔记已保存")
        }
    }
    private func finishEditor() {
        guard data.draft == nil || mutate({ $0.draft = nil }) else { return }
        endEditing()
    }
    private func endEditing() {
        timer?.cancel()
        pendingSince = nil
        pop()
        draftSaved = false
        recoveredReportName = nil
        if data.quick != quick { schedule() }
    }
    func deleteCurrent() {
        let p = page == .plan
        let id = p ? plan.id : note.id
        let title = p ? plan.title : note.displayTitle
        question = Question(
            title: p ? "删除这项计划？" : "删除这篇笔记？",
            body: "「\(String(title.prefix(35)))」" + (p ? (plan.kind == .habit ? "和所有打卡记录" : "和所属里程碑") : "")
                + "将从本机删除，无法撤销。",
            action: "删除", dangerous: true
        ) {
            if self.mutate({ $0.delete(id) }) {
                self.endEditing()
                self.toast("已删除")
            }
        }
    }
    func deleteTag(_ tag: Tag) {
        let count =
            data.plans.filter { $0.tags.contains(tag.id) }.count
            + data.notes.filter { $0.tags.contains(tag.id) }.count
        question = Question(
            title: "删除「\(tag.name)」？", body: "将移除 \(count) 条记录上的标签，保留原有计划与笔记。", action: "删除标签", dangerous: true
        ) {
            if self.mutate({ $0.removeTag(tag.id) }) {
                if self.filter == tag.id { self.filter = nil }
                if self.searchTag == tag.id { self.searchTag = nil }
                if self.options.tag == tag.id { self.options.tag = nil }
                self.originalPlan.tags.removeAll { $0 == tag.id }
                self.originalNote.tags.removeAll { $0 == tag.id }
                self.plan.tags.removeAll { $0 == tag.id }
                self.note.tags.removeAll { $0 == tag.id }
            }
        }
    }
    func generate(_ requested: ReportOptions) {
        let build = {
            self.options = requested
            self.report = Reports.build(requested, from: self.data)
            self.reportText = self.report.markdown
            self.editing = false
            self.recoveredReportName = nil
            if self.page != .report { self.push(.report) }
        }
        if page == .report && draft != nil {
            question = Question(title: "重新生成报告？", body: "调整条件会覆盖手动编辑的内容。", action: "重新生成", dangerous: true) {
                if self.mutate({ $0.draft = nil }) { build() }
            }
        } else {
            build()
        }
    }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        toast("已复制到剪贴板")
    }
    func exportFile(_ text: String, name: String) {
        guard !fileDialog else { return }
        let picker = NSSavePanel()
        picker.nameFieldStringValue = name
        picker.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        picker.canCreateDirectories = true
        picker.title = "导出 Markdown"
        fileDialog = true
        suspendClose = true
        pinAction(true)
        picker.begin { [self] result in
            defer {
                fileDialog = false
                suspendClose = false
                pinAction(pinned)
            }
            guard result == .OK, let url = picker.url else { return }
            do {
                try Markdown.write(text, to: url)
                if page == .export { pop() }
                toast("已保存到 \(url.lastPathComponent)")
            } catch { self.error = "写入失败，请重新选择位置。\n" + error.localizedDescription }
        }
    }
}
