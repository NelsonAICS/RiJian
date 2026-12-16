import Foundation

enum PlanKind: String, CaseIterable {
    case daily = "单日计划"
    case deadline = "截止倒计时"
    case habit = "每日打卡"
}

extension Days {
    static func distance(from start: Date, to end: Date) -> Int {
        calendar.dateComponents([.day], from: self.start(start), to: self.start(end)).day ?? 0
    }
}

extension Plan {
    // A non-nil set, even when empty, denotes a habit. Old records lack both optional fields.
    var kind: PlanKind { checkIns != nil ? .habit : (endDay == nil ? .daily : .deadline) }

    func includes(_ key: String) -> Bool {
        key >= day && (endDay.map { key <= $0 } ?? true)
    }

    // One shared deadline stays visible after its due date until it is completed.
    func overlaps(from first: String, through last: String, today: String) -> Bool {
        guard first <= last, day <= last else { return false }
        switch kind {
        case .daily: return day >= first
        case .habit: return endDay.map { $0 >= first } ?? true
        case .deadline:
            let finalDay = completed.map { max(day, Days.key($0)) } ?? max(endDay ?? day, today)
            return finalDay >= first
        }
    }

    func isDone(on date: Date) -> Bool { checkIns?.contains(Days.key(date)) ?? done }

    func canCheckIn(on date: Date, today: Date) -> Bool {
        kind == .habit && Days.start(date) <= Days.start(today) && includes(Days.key(date))
    }

    mutating func toggleCheckIn(on date: Date, today: Date) throws {
        guard canCheckIn(on: date, today: today) else { throw InputIssue("只能在计划周期内为今天或过去的日期打卡。") }
        let key = Days.key(date)
        if checkIns?.remove(key) == nil { checkIns?.insert(key) }
    }

    func streak(through date: Date) -> Int {
        guard let checkIns else { return 0 }
        var cursor = date
        var result = 0
        while checkIns.contains(Days.key(cursor)) {
            result += 1
            cursor = Days.add(-1, to: cursor)
        }
        return result
    }

    // Today's check-in is still possible, so yesterday's streak remains active until midnight.
    func currentStreak(on date: Date, today: Date) -> Int {
        let today = Days.start(today)
        let anchor = min(Days.start(date), today, endDay.map(Days.read) ?? today)
        let last = anchor == today && !isDone(on: today) ? Days.add(-1, to: today) : anchor
        return streak(through: last)
    }

    var dueDate: Date? {
        guard kind == .deadline, let endDay else { return nil }
        let end = Days.read(endDay)
        guard let minute else { return Days.add(1, to: end) }
        return Days.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: end)
    }

    func countdown(at now: Date) -> String {
        guard let endDay, let dueDate else { return "" }
        if done { return "已完成" }
        let days = Days.distance(from: now, to: Days.read(endDay))
        if days < 0 { return "已逾期 \(-days) 天" }
        if now >= dueDate { return "已逾期" }
        if minute != nil && dueDate.timeIntervalSince(now) <= 86400 {
            let minutes = Int(ceil(dueDate.timeIntervalSince(now) / 60))
            return minutes < 60 ? "还剩 \(minutes) 分钟" : "还剩 \(minutes / 60) 小时 \(minutes % 60) 分"
        }
        return days == 0 ? "今天截止" : "还剩 \(days) 天"
    }

    var scheduleDescription: String {
        switch kind {
        case .daily: return "计划　·　\(day)　·　\(progress)%"
        case .deadline: return "截止 \(endDay ?? day)　·　\(progress)%"
        case .habit: return "每日打卡　·　累计 \(checkIns?.count ?? 0) 天"
        }
    }

    enum Phase: String, CaseIterable {
        case active = "进行中"
        case future = "未开始"
        case ended = "已结束"
    }

    func phase(today: String) -> Phase {
        if done || (kind == .habit && endDay.map { $0 < today } == true) { return .ended }
        return day > today ? .future : .active
    }
}

extension Library {
    func unfinishedDaily(on date: Date, tag: UUID? = nil) -> [Plan] {
        plans(on: date, tag: tag).filter { $0.kind == .daily && !$0.done }
    }

    func persistentPlans(tag: UUID? = nil) -> [Plan] {
        plans.filter { p in p.kind != .daily && (tag.map(p.tags.contains) ?? true) }
            .sorted { ($0.endDay ?? "~", $0.day, $0.title) < ($1.endDay ?? "~", $1.day, $1.title) }
    }
}
