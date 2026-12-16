import Foundation

enum Template: String, CaseIterable, Identifiable {
    case daily = "简明日报"
    case weekly = "每周回顾"
    case project = "项目进展"
    var id: String { rawValue }
    var short: String { self == .daily ? "日报" : self == .weekly ? "周报" : "项目" }
    var length: Int { self == .daily ? 1 : 7 }
}

struct ReportOptions: Equatable {
    var style = Template.daily
    var date = Date()
    var tag: UUID?
    var notes = false
    var start: Date { style == .daily ? Days.start(date) : Days.monday(date) }
    var end: Date { Days.add(style.length, to: start) }
    var range: String { Days.key(start) + (style == .daily ? "" : " 至 " + Days.key(Days.add(-1, to: end))) }
    var filename: String { style.rawValue + "_" + Days.key(start) + ".md" }
}

struct Report {
    struct Section: Identifiable {
        var name: String
        var symbol: String
        var lines: [String]
        var id: String { name }
    }
    var title: String
    var range: String
    var total: Int
    var done: Int
    var sections: [Section]
    var markdown: String
}

enum Reports {
    static func build(_ opts: ReportOptions, from data: Library, now: Date = Date(), bundle: Bundle = .main)
        -> Report
    {
        let start = opts.start
        let stop = opts.end
        let nextEnd = Days.add(opts.style.length, to: stop)
        let within: (Date) -> Bool = { $0 >= start && $0 < stop && $0 <= now }
        let matches: ([UUID]) -> Bool = { ids in opts.tag.map(ids.contains) ?? true }
        var snapshots: [UUID: PlanEvent] = [:]
        var changed = Set<UUID>()
        for event in data.events where event.at < stop && event.at <= now {
            let id = event.plan.id
            if let prior = snapshots[id], (prior.at, prior.sequence) > (event.at, event.sequence) { continue }
            snapshots[id] = event
        }
        for event in data.events where within(event.at) && event.activity { changed.insert(event.plan.id) }
        let period = Days.key(start)..<Days.key(stop)
        let nextPeriod = Days.key(stop)..<Days.key(nextEnd)
        var complete = [String]()
        var ongoing = [String]()
        var pending = [String]()
        var upcoming = [String]()
        var reached = [String]()
        let last = Days.key(Days.add(-1, to: stop))
        let today = Days.key(now)
        // Report a correction on the day it belongs to, even if it was entered later.
        let habits = data.plans.compactMap { current -> Plan? in
            guard let checks = current.checkIns, current.created <= now else { return nil }
            var habit = snapshots[current.id]?.plan ?? current
            guard habit.kind == .habit else { return nil }
            if snapshots[current.id] == nil && !checks.contains(where: period.contains) { return nil }
            habit.checkIns = checks
            return habit
        }
        let plans = (snapshots.values.map(\.plan).filter { $0.kind != .habit } + habits).sorted {
            ($0.created, $0.id.uuidString) > ($1.created, $1.id.uuidString)
        }
        for p in plans where matches(p.tags) {
            if nextPeriod.contains(p.day) && !p.done { upcoming.append(p.title) }
            guard p.overlaps(from: period.lowerBound, through: last, today: today) || changed.contains(p.id)
            else { continue }
            if let checks = p.checkIns {
                let firstDay = max(p.day, period.lowerBound)
                let lastDay = min(p.endDay ?? last, last)
                let target = Days.distance(from: Days.read(firstDay), to: Days.read(lastDay)) + 1
                guard target > 0 else { continue }
                let hits = checks.filter { period.contains($0) && $0 <= today && p.includes($0) }.count
                let line = p.title + "　打卡 \(hits)/\(target) 天"
                if hits == target {
                    complete.append(line)
                } else if hits > 0 {
                    ongoing.append(line)
                } else {
                    pending.append(line)
                }
                continue
            }
            let title = p.title + (p.endDay.map { "（\($0) 截止）" } ?? "")
            if p.done {
                guard let time = p.completed, within(time) else { continue }
                complete.append(title)
            } else if p.progress > 0 || p.stepCount > 0 {
                var s = "\(title)　\(p.progress)%"
                if p.mode == .milestones { s += "（\(p.stepCount)/\(p.steps.count) 里程碑）" }
                ongoing.append(s)
            } else {
                pending.append(title)
            }
            for step in p.steps where step.completed.map(within) == true {
                reached.append(p.title + " · " + step.title)
            }
        }
        let daily = opts.style == .daily
        var sections: [Report.Section] = [
            .init(name: daily ? "今日完成" : "本周完成", symbol: "checkmark.circle", lines: complete),
            .init(name: "进行中", symbol: "chart.pie", lines: ongoing),
            .init(name: "待开始", symbol: "clock", lines: pending),
        ]
        if opts.style == .project { sections.append(.init(name: "已达成的里程碑", symbol: "flag", lines: reached)) }
        sections.append(.init(name: daily ? "明日计划" : "下周计划", symbol: "calendar", lines: upcoming))
        let suffix = opts.tag.flatMap(data.tag).map { " · " + $0.name } ?? ""
        var fill = ["标签后缀": Markdown.escape(suffix), "日期范围": opts.range, "可选笔记段落": ""]
        for s in sections {
            fill[s.name] =
                s.lines.isEmpty ? "暂无记录" : s.lines.map { "- " + Markdown.escape($0) }.joined(separator: "\n")
        }
        if opts.notes {
            let notes = data.notes.filter { within($0.updated) && matches($0.tags) }.sorted {
                $0.updated > $1.updated
            }
            let body = notes.map { "### " + Markdown.escape($0.displayTitle) + "\n\n" + $0.body }.joined(
                separator: "\n\n")
            fill["可选笔记段落"] = "## 相关笔记\n\n" + (notes.isEmpty ? "暂无记录" : body)
            sections.append(
                .init(name: "相关笔记", symbol: "note.text", lines: notes.map { $0.displayTitle + "\n" + $0.body }))
        }
        let fallback =
            "# \(opts.style.rawValue){{标签后缀}}\n\n{{日期范围}}\n\n"
            + sections.filter { $0.name != "相关笔记" }.map { "## \($0.name)\n\n{{\($0.name)}}" }.joined(
                separator: "\n\n") + "\n\n{{可选笔记段落}}"
        let template =
            bundle.url(forResource: "模板-" + opts.style.rawValue, withExtension: "md")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? fallback
        let text = render(template, values: fill)
        return Report(
            title: opts.style.rawValue + suffix, range: opts.range,
            total: complete.count + ongoing.count + pending.count, done: complete.count,
            sections: sections, markdown: text)
    }

    // Inspect placeholders only in the original template, never in personal notes.
    static func render(_ template: String, values: [String: String]) -> String {
        var rest = template[...]
        var result = ""
        while let a = rest.range(of: "{{"), let b = rest[a.upperBound...].range(of: "}}") {
            let key = String(rest[a.upperBound..<b.lowerBound])
            result += rest[..<a.lowerBound] + (values[key] ?? "{{\(key)}}")
            rest = rest[b.upperBound...]
        }
        return (result + rest).trimmingCharacters(in: .newlines) + "\n"
    }
}

struct ExportBatch {
    var plans: [Plan]
    var notes: [Note]
    var title: String
    var name: String
    private var range: ClosedRange<String>?
    var empty: Bool { plans.isEmpty && notes.isEmpty }

    init(data: Library, from: Date, through: Date, plans: Bool, notes: Bool) {
        let a = Days.key(from)
        let b = Days.key(through)
        let today = Days.key(.now)
        if a <= b { range = a...b }
        self.plans =
            plans
            ? data.plans.filter { $0.overlaps(from: a, through: b, today: today) }
                .sorted { ($0.day, $0.created) < ($1.day, $1.created) } : []
        self.notes =
            notes
            ? data.notes.filter {
                let d = Days.key($0.updated)
                return d >= a && d <= b
            }
            .sorted { $0.updated > $1.updated } : []
        title = a + " 至 " + b
        name = "日笺_" + a + (a == b ? "" : "_" + b) + ".md"
    }
    init(plan: Plan) {
        plans = [plan]
        notes = []
        title = ""
        name = Markdown.filename(plan.title)
    }
    init(note: Note) {
        plans = []
        notes = [note]
        title = ""
        name = Markdown.filename(note.displayTitle)
    }
    func document(in library: Library) -> String {
        func labels(_ ids: [UUID]) -> String {
            library.labels(ids).map { "　#" + Markdown.escape($0.name) }.joined()
        }
        var parts: [String] = title.isEmpty ? [] : ["# 日笺记录", title]
        if !plans.isEmpty {
            parts.append("## 计划")
            parts.append(
                plans.map { p in
                    var row: String
                    if let checks = p.checkIns {
                        let dates = checks.filter { range?.contains($0) ?? true }.sorted()
                        row = "- \(Markdown.escape(p.title))　每日打卡　\(p.day) 至 \(p.endDay ?? "长期")" + labels(p.tags)
                        row +=
                            "\n  - 打卡 \(dates.count) 天" + (dates.isEmpty ? "" : "　" + dates.joined(separator: "、"))
                    } else {
                        row = "- [\(p.done ? "x" : " ")] \(Markdown.escape(p.title))　\(p.day)"
                        if let end = p.endDay { row += " 至 " + end }
                        if let m = p.minute { row += " " + Days.time(m) }
                        if p.endDay != nil { row += " 截止" }
                        row += "　\(p.progress)%" + labels(p.tags)
                    }
                    if !p.memo.isEmpty { row += "\n  " + p.memo.replacingOccurrences(of: "\n", with: "\n  ") }
                    for s in p.steps where p.mode == .milestones {
                        row += "\n  - [\(s.completed == nil ? " " : "x")] " + Markdown.escape(s.title)
                    }
                    return row
                }.joined(separator: "\n"))
        }
        if !notes.isEmpty {
            parts.append("## 笔记")
            parts.append(
                notes.map { n in
                    "### " + Markdown.escape(n.displayTitle) + "\n\n" + Days.key(n.updated) + " "
                        + Days.time(Days.minutes(n.updated)) + labels(n.tags) + "\n\n" + n.body
                }.joined(separator: "\n\n---\n\n"))
        }
        return parts.joined(separator: "\n\n") + "\n"
    }
}

enum Markdown {
    static func escape(_ s: String) -> String {
        let reserved = "\\\u{60}*_[]<>#|"
        return s.reduce(into: "") { text, ch in
            if reserved.contains(ch) { text.append("\\") }
            text.append(ch)
        }
    }
    static func filename(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        var result = name.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(
            in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
        while result.utf8.count > 200 { result.removeLast() }
        return (result.isEmpty ? "日笺记录" : result) + ".md"
    }
    static func write(_ text: String, to url: URL) throws {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(
            of: "\r", with: "\n")
        try Data(normalized.utf8).write(to: url, options: .atomic)
    }
}
