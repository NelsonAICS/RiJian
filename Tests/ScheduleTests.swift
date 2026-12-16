import XCTest

final class ScheduleTests: XCTestCase {
    let monday = Days.read("2026-12-14")
    let tuesday = Days.read("2026-12-15")
    let wednesday = Days.read("2026-12-16")

    func testLegacyPlanAndDraftDecodeAsSingleDay() throws {
        let p = Plan(title: "旧版计划", day: Days.key(monday), mode: .manual, manual: 55)
        let bytes = try JSONEncoder().encode(Draft.plan(p))
        let json = String(decoding: bytes, as: UTF8.self)
        XCTAssertFalse(json.contains("checkIns"))
        XCTAssertFalse(json.contains("endDay"))
        guard case .plan(let restored) = try JSONDecoder().decode(Draft.self, from: bytes) else {
            return XCTFail("无法恢复单日草稿")
        }
        XCTAssertEqual(restored, p)
        XCTAssertEqual(restored.kind, .daily)
        let l = Library(plans: [restored])
        XCTAssertEqual(l.plans(on: monday), [p])
        XCTAssertTrue(l.plans(on: tuesday).isEmpty)
    }

    func testDeadlineIncludesEndDayAndStaysVisibleUntilCompletion() throws {
        var l = Library()
        try l.upsert(Plan(title: "交稿", day: Days.key(monday), endDay: Days.key(tuesday)), at: monday)
        var p = l.plans[0]
        XCTAssertEqual(p.phase(today: "2026-12-13"), .future)
        XCTAssertEqual(p.countdown(at: monday), "还剩 1 天")
        XCTAssertEqual(p.countdown(at: wednesday.addingTimeInterval(-1)), "今天截止")
        XCTAssertEqual(p.countdown(at: wednesday), "已逾期 1 天")
        XCTAssertTrue(l.plans(on: wednesday, today: tuesday).isEmpty)
        XCTAssertEqual(l.plans(on: wednesday, today: wednesday), [p])
        p.toggle(at: wednesday)
        try l.upsert(p, at: wednesday)
        let next = Days.add(1, to: wednesday)
        XCTAssertTrue(l.plans(on: next, today: next).isEmpty)
        XCTAssertEqual(l.plans(on: wednesday, today: next).first?.phase(today: Days.key(next)), .ended)
        XCTAssertEqual(Reports.build(.init(date: tuesday), from: l, now: next).done, 0)
        XCTAssertEqual(Reports.build(.init(date: wednesday), from: l, now: next).done, 1)
    }

    func testTimedDeadlineAndInvalidPeriod() throws {
        var p = Plan(title: "评审", day: Days.key(tuesday), minute: 30, endDay: Days.key(tuesday))
        XCTAssertEqual(p.countdown(at: tuesday), "还剩 30 分钟")
        XCTAssertEqual(p.countdown(at: tuesday.addingTimeInterval(1800)), "已逾期")
        p.endDay = Days.key(monday)
        XCTAssertThrowsError(try p.validated())
    }

    func testHabitRangeAndBackfill() throws {
        var p = Plan(title: "阅读", day: Days.key(monday), endDay: Days.key(wednesday), checkIns: [])
        XCTAssertThrowsError(try p.toggleCheckIn(on: Days.add(-1, to: monday), today: monday))
        XCTAssertThrowsError(try p.toggleCheckIn(on: wednesday, today: tuesday))
        try p.toggleCheckIn(on: monday, today: wednesday)
        XCTAssertEqual(p.currentStreak(on: tuesday, today: tuesday), 1)
        XCTAssertEqual(p.currentStreak(on: wednesday, today: wednesday), 0)
        try p.toggleCheckIn(on: wednesday, today: wednesday)
        XCTAssertEqual(p.streak(through: wednesday), 1)
        try p.toggleCheckIn(on: tuesday, today: wednesday)
        XCTAssertEqual(p.streak(through: wednesday), 3)
        try p.toggleCheckIn(on: tuesday, today: wednesday)
        XCTAssertFalse(p.isDone(on: tuesday))
        XCTAssertEqual(p.checkIns?.count, 2)
        XCTAssertFalse(p.canCheckIn(on: Days.add(1, to: wednesday), today: Days.add(2, to: wednesday)))
        XCTAssertEqual(p.phase(today: "2026-12-17"), .ended)
        p.day = Days.key(tuesday)
        XCTAssertThrowsError(try p.validated())
    }

    func testWeeklyDeduplicationAndExportOfBackfilledDates() throws {
        var l = Library()
        let sunday = Days.add(-1, to: monday)
        let tag = l.tags[0].id
        try l.upsert(
            Plan(title: "练琴", day: Days.key(sunday), tags: [tag], endDay: Days.key(wednesday), checkIns: []),
            at: sunday)
        var p = l.plans[0]
        for date in [sunday, monday, wednesday] {
            try p.toggleCheckIn(on: date, today: wednesday)
            try l.upsert(p, at: wednesday)
        }
        XCTAssertEqual(l.events.count, 1)
        try l.upsert(
            Plan(title: "演出筹备", day: Days.key(sunday), mode: .manual, manual: 65, endDay: "2026-12-22"), at: sunday
        )
        let week = Reports.build(.init(style: .weekly, date: monday), from: l, now: wednesday)
        XCTAssertEqual(week.total, 2)
        XCTAssertTrue(week.markdown.contains("打卡 2/3 天"))
        XCTAssertTrue(week.markdown.contains("65%"))
        let yesterday = Reports.build(.init(date: monday, tag: tag), from: l, now: wednesday)
        XCTAssertEqual(yesterday.total, 1)
        XCTAssertEqual(yesterday.done, 1)
        var renamed = p
        renamed.title = "每日练习"
        renamed.tags = []
        try l.upsert(renamed, at: wednesday)
        let historical = Reports.build(.init(date: monday, tag: tag), from: l, now: wednesday)
        XCTAssertTrue(historical.markdown.contains("练琴"))
        XCTAssertEqual(historical.done, 1)
        let export = ExportBatch(data: l, from: monday, through: tuesday, plans: true, notes: false)
        XCTAssertEqual(export.plans.count, 2)
        let text = export.document(in: l)
        XCTAssertTrue(text.contains("打卡 1 天　2026-12-14"))
        XCTAssertFalse(text.contains("2026-12-13、"))
        XCTAssertTrue(ExportBatch(plan: p).document(in: l).contains("打卡 3 天"))
    }

    @MainActor func testPersistentRecordsAndDraftSurviveDiskReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("habits.store")
        let store = try RecordStore(url: url)
        var l = store.library
        try l.upsert(Plan(title: "交稿", day: Days.key(monday), endDay: Days.key(wednesday)), at: monday)
        try l.upsert(Plan(title: "运动", day: Days.key(monday), checkIns: [Days.key(tuesday)]), at: tuesday)
        l.draft = .plan(Plan(title: "新习惯", checkIns: []))
        try store.save(l)
        let reopened = try RecordStore(url: url).library
        XCTAssertEqual(reopened.persistentPlans(), l.persistentPlans())
        XCTAssertEqual(reopened.events, l.events)
        XCTAssertEqual(reopened.draft, l.draft)
    }
}
