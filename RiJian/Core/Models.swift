import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var normalized: String { precomposedStringWithCompatibilityMapping.lowercased() }
    var onlyLine: String { components(separatedBy: .newlines).joined(separator: " ").trimmed }
}

enum Days {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .autoupdatingCurrent
        c.firstWeekday = 2
        return c
    }
    static func start(_ d: Date) -> Date { calendar.startOfDay(for: d) }
    static func add(_ n: Int, to d: Date) -> Date { calendar.date(byAdding: .day, value: n, to: d)! }
    static func monday(_ d: Date) -> Date { add(-((calendar.component(.weekday, from: d) + 5) % 7), to: start(d)) }
    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func read(_ key: String) -> Date {
        let c = key.split(separator: "-").compactMap { Int($0) }
        guard c.count == 3 else { return start(Date()) }
        return calendar.date(from: DateComponents(year: c[0], month: c[1], day: c[2])) ?? start(Date())
    }
    static func label(_ d: Date, weekday: Bool = false) -> String {
        let c = calendar.dateComponents([.month, .day, .weekday], from: d)
        let days = ["日", "一", "二", "三", "四", "五", "六"]
        return "\(c.month!)月\(c.day!)日" + (weekday ? "  周" + days[c.weekday! - 1] : "")
    }
    static func time(_ n: Int) -> String { String(format: "%02d:%02d", n / 60, n % 60) }
    static func minutes(_ d: Date) -> Int {
        calendar.component(.hour, from: d) * 60 + calendar.component(.minute, from: d)
    }
}

struct Tag: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var color: Int
    static var defaults: [Tag] {
        ["工作", "学习", "生活", "灵感", "健康", "旅行"].enumerated().map { Tag(name: $1, color: $0) }
    }
    static func clean(_ name: String) -> String {
        String(name.trimmed.drop(while: { $0 == "#" || $0 == "＃" })).trimmed
    }
}

enum ProgressMode: String, Codable, CaseIterable {
    case check = "仅勾选"
    case manual = "百分比"
    case milestones = "里程碑"
}

struct Step: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var completed: Date?
    mutating func toggle(_ date: Date = .now) { completed = completed == nil ? date : nil }
}

struct Plan: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var memo = ""
    var day = Days.key(.now)
    var minute: Int?
    var tags: [UUID] = []
    var mode = ProgressMode.check
    var manual = 0
    var previous = 0
    var steps: [Step] = []
    var completed: Date?
    var created = Date()
    var updated = Date()

    var endDay: String?
    var checkIns: Set<String>?

    var stepCount: Int { steps.filter { $0.completed != nil }.count }
    var progress: Int {
        switch mode {
        case .check: return completed == nil ? 0 : 100
        case .manual: return manual
        case .milestones:
            guard !steps.isEmpty else { return 0 }
            if stepCount == steps.count { return 100 }
            return min(99, Int((Double(stepCount) * 100 / Double(steps.count)).rounded()))
        }
    }
    var done: Bool { progress == 100 }

    mutating func toggle(at time: Date = .now) {
        guard kind != .habit else { return }
        let wasDone = done
        switch mode {
        case .check: completed = wasDone ? nil : time
        case .manual:
            if !wasDone { previous = manual }
            manual = wasDone ? min(99, previous) : 100
        case .milestones:
            if wasDone {
                steps[steps.count - 1].completed = nil
            } else {
                for i in steps.indices where steps[i].completed == nil { steps[i].completed = time }
            }
        }
        completed = done ? time : nil
    }

    mutating func changeMode(_ value: ProgressMode) {
        guard mode != value else { return }
        let percent = progress
        if value == .manual { manual = percent }
        if value == .milestones && steps.isEmpty { steps = [Step()] }
        completed = percent == 100 ? (completed ?? Date()) : nil
        mode = value
    }

    func validated() throws -> Plan {
        var p = self
        p.title = title.onlyLine
        guard !p.title.isEmpty && p.title.count <= 120 else { throw InputIssue("请填写 1 至 120 个字的计划标题。") }
        if let endDay, endDay < day { throw InputIssue("结束日期不能早于开始日期。") }
        if let checkIns {
            guard checkIns.allSatisfy(includes) else { throw InputIssue("调整后的日期范围需要包含已有的打卡记录。") }
            p.mode = .check
            p.manual = 0
            p.previous = 0
            p.minute = nil
            p.completed = nil
            p.steps = []
            return p
        }
        guard (0...100).contains(manual) else { throw InputIssue("进度应为 0 到 100 的整数。") }
        if mode == .milestones {
            guard !steps.isEmpty, steps.allSatisfy({ !$0.title.trimmed.isEmpty }) else {
                throw InputIssue("请填写里程碑名称，或移除空白步骤。")
            }
            for i in p.steps.indices { p.steps[i].title = p.steps[i].title.onlyLine }
        } else {
            p.steps = []
        }
        return p
    }
}

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var body = ""
    var tags: [UUID] = []
    var pinned = false
    var created = Date()
    var updated = Date()
    var displayTitle: String { title.trimmed.isEmpty ? "无标题笔记" : title.onlyLine }
    var summary: String { body.split(whereSeparator: \.isNewline).first.map(String.init) ?? "暂无正文" }
}

struct PlanEvent: Codable, Identifiable, Equatable {
    var id = UUID()
    var at: Date
    var sequence: Int
    var plan: Plan
    var activity: Bool
}

enum Draft: Codable, Equatable {
    case plan(Plan)
    case note(Note, Int)
    case report(String, String)
    var text: String {
        switch self {
        case .plan(let p): return ([p.title, p.memo] + p.steps.map(\.title)).joined(separator: "\n")
        case .note(let n, _): return n.title + "\n\n" + n.body
        case .report(_, let text): return text
        }
    }
    mutating func removeTag(_ id: UUID) {
        switch self {
        case .plan(var p):
            p.tags.removeAll { $0 == id }
            self = .plan(p)
        case .note(var n, let cursor):
            n.tags.removeAll { $0 == id }
            self = .note(n, cursor)
        case .report: break
        }
    }
}
struct InputIssue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Library: Equatable {
    var plans: [Plan] = []
    var notes: [Note] = []
    var tags: [Tag] = Tag.defaults
    var events: [PlanEvent] = []
    var draft: Draft?
    var quick = ""
    func tag(_ id: UUID) -> Tag? { tags.first { $0.id == id } }
    func labels(_ ids: [UUID]) -> [Tag] { ids.compactMap(tag) }
    func plans(on d: Date, tag: UUID? = nil, today: Date = .now) -> [Plan] {
        let key = Days.key(d)
        let current = Days.key(today)
        return plans.filter { p in
            p.overlaps(from: key, through: key, today: current) && (tag.map(p.tags.contains) ?? true)
        }
        .sorted { ($0.created, $0.id.uuidString) > ($1.created, $1.id.uuidString) }
    }
    mutating func upsert(_ plan: Plan, at date: Date = .now) throws {
        var p = try plan.validated()
        let old = plans.first { $0.id == p.id }
        p.completed = p.done ? (old?.completed ?? date) : nil
        if p.mode == .manual && p.manual < 100 { p.previous = p.manual }
        if p.mode == .manual && p.done, let old, !old.done { p.previous = old.progress }
        for i in p.steps.indices where p.steps[i].completed != nil {
            let id = p.steps[i].id
            p.steps[i].completed = old?.steps.first(where: { $0.id == id })?.completed ?? date
        }
        if p == old { return }
        if old == nil { p.created = date }
        p.updated = date
        plans.removeAll { $0.id == p.id }
        plans.append(p)
        // Check-ins carry their own local day. Keep one ledger, not a full copy in every event.
        if p.kind == .habit {
            p.checkIns = []
            if var prior = old, prior.kind == .habit {
                prior.checkIns = []
                prior.updated = p.updated
                if prior == p { return }
            }
        }
        let activity =
            p.progress != (old?.progress ?? 0)
            || Set(p.steps.filter { $0.completed != nil }.map(\.id))
                != Set((old?.steps ?? []).filter { $0.completed != nil }.map(\.id))
        events.append(PlanEvent(at: date, sequence: (events.last?.sequence ?? 0) + 1, plan: p, activity: activity))
    }
    mutating func upsert(_ note: Note, at date: Date = .now) throws {
        var n = note
        n.title = n.title.onlyLine
        guard !n.title.isEmpty || !n.body.trimmed.isEmpty else { throw InputIssue("请写下标题或笔记内容。") }
        guard n.title.count <= 120 else { throw InputIssue("笔记标题最多 120 个字。") }
        let old = notes.first { $0.id == n.id }
        if old == nil { n.created = date }
        if old?.title != n.title || old?.body != n.body || old?.tags != n.tags { n.updated = date }
        notes.removeAll { $0.id == n.id }
        notes.append(n)
    }
    mutating func putTag(_ tag: Tag) throws {
        var t = tag
        t.name = Tag.clean(tag.name)
        guard (1...16).contains(t.name.count) else { throw InputIssue("标签名称应为 1 至 16 个字。") }
        guard !tags.contains(where: { $0.id != t.id && $0.name.normalized == t.name.normalized })
        else { throw InputIssue("已有同名标签，请换个名称。") }
        if let i = tags.firstIndex(where: { $0.id == t.id }) { tags[i] = t } else { tags.append(t) }
    }
    mutating func removeTag(_ id: UUID) {
        tags.removeAll { $0.id == id }
        for i in plans.indices { plans[i].tags.removeAll { $0 == id } }
        for i in notes.indices { notes[i].tags.removeAll { $0 == id } }
        for i in events.indices where events[i].plan.tags.contains(id) {
            events[i].plan.tags.removeAll { $0 == id }
        }
        draft?.removeTag(id)
    }
    mutating func delete(_ id: UUID) {
        plans.removeAll { $0.id == id }
        notes.removeAll { $0.id == id }
        events.removeAll { $0.plan.id == id }
        switch draft {
        case .plan(let p) where p.id == id: draft = nil
        case .note(let n, _) where n.id == id: draft = nil
        default: break
        }
    }
}
