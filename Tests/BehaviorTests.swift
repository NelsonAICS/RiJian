import Foundation
import XCTest

final class BehaviorTests: XCTestCase {
    let sunday = Days.read("2026-12-13")
    var monday: Date { Days.add(1, to: sunday) }
    var tuesday: Date { Days.add(2, to: sunday) }

    func testManualReopenAndLimits() throws {
        var p = Plan(title: "阅读", mode: .manual, manual: 65)
        p.toggle()
        XCTAssertEqual(p.progress, 100)
        p.toggle()
        XCTAssertEqual(p.progress, 65)
        p.manual = 101
        XCTAssertThrowsError(try p.validated())
        XCTAssertThrowsError(try Plan(title: "  ").validated())
        XCTAssertThrowsError(try Plan(title: "里程碑", mode: .milestones).validated())
        var l = Library()
        p.manual = 45
        try l.upsert(p)
        p.manual = 100
        try l.upsert(p)
        p = l.plans[0]
        p.toggle()
        XCTAssertEqual(p.progress, 45)
    }
    func testSteps() throws {
        var p = Plan(title: "进度", mode: .milestones, steps: (1...4).map { Step(title: "\($0)") })
        p.steps[0].toggle()
        p.steps[1].toggle()
        XCTAssertEqual(p.progress, 50)
        p.steps[2].toggle()
        XCTAssertEqual(p.progress, 75)
        p.toggle()
        XCTAssertTrue(p.done)
        p.steps.append(Step(title: "5"))
        XCTAssertEqual(p.progress, 80)
        p.toggle()
        p.toggle()
        XCTAssertEqual(p.progress, 80)
        p.steps = (1...250).map { Step(title: "\($0)", completed: $0 == 1 ? nil : Date()) }
        XCTAssertEqual(p.progress, 99)
        p.changeMode(.manual)
        XCTAssertEqual(try p.validated().steps.count, 0)
        XCTAssertEqual(p.manual, 99)
    }
    func testDailySnapshotReopeningAndMondayBoundary() throws {
        var l = Library()
        var p = Plan(title: "发布", day: Days.key(sunday), mode: .manual, manual: 35)
        try l.upsert(p, at: sunday.addingTimeInterval(60))
        p.toggle(at: monday)
        try l.upsert(p, at: monday)
        p.toggle(at: tuesday)
        try l.upsert(p, at: tuesday)
        let a = Reports.build(.init(date: sunday), from: l, now: tuesday)
        XCTAssertEqual(a.done, 0)
        XCTAssertTrue(a.markdown.contains("35%"))
        let b = Reports.build(.init(date: monday), from: l, now: tuesday)
        XCTAssertEqual(b.done, 1)
        XCTAssertEqual(b.total, 1)
        let c = Reports.build(.init(style: .weekly, date: tuesday), from: l, now: tuesday)
        XCTAssertEqual(c.total, 1)
        XCTAssertEqual(c.done, 0)
        XCTAssertTrue(c.markdown.contains("35%"))
        XCTAssertEqual(Days.key(Days.monday(Days.read("2027-01-01"))), "2026-12-28")
    }
    func testLateSundayAndMidnight() throws {
        var l = Library()
        try l.upsert(Plan(title: "甲", day: Days.key(sunday), completed: monday), at: monday.addingTimeInterval(-1))
        try l.upsert(Plan(title: "乙", day: Days.key(monday), completed: monday), at: monday)
        let week1 = Reports.build(.init(style: .weekly, date: sunday), from: l, now: tuesday)
        let week2 = Reports.build(.init(style: .weekly, date: monday), from: l, now: tuesday)
        XCTAssertEqual(week1.done, 1)
        XCTAssertEqual(week2.done, 1)
        XCTAssertFalse(week2.markdown.contains("甲"))
        XCTAssertTrue(week2.markdown.contains("乙"))
    }
    func testTagsKeepRecordsAndRejectDuplicates() throws {
        var l = Library()
        let tag = Tag(name: "  #AppＡ ", color: 0)
        try l.putTag(tag)
        XCTAssertEqual(l.tag(tag.id)?.name, "AppＡ")
        XCTAssertThrowsError(try l.putTag(Tag(name: "appa", color: 1)))
        try l.upsert(Plan(title: "标题", tags: [tag.id]))
        try l.upsert(Note(body: "原文", tags: [tag.id]))
        l.removeTag(tag.id)
        XCTAssertTrue(l.plans[0].tags.isEmpty && l.notes[0].tags.isEmpty && l.events[0].plan.tags.isEmpty)
        XCTAssertEqual(l.notes[0].body, "原文")
    }
    func testTemplatesPrivacyAndCounts() throws {
        var l = Library()
        let work = l.tags[0].id
        for i in 1...5 {
            try l.upsert(
                Plan(
                    title: "计划\(i)", day: Days.key(monday), tags: i == 1 ? [work] : [],
                    completed: i <= 2 ? monday : nil), at: monday)
        }
        for i in 1...2 { try l.upsert(Note(body: "私人\(i) {{日期范围}}", tags: [work]), at: monday) }
        let bundle = Bundle(for: Self.self)
        for style in Template.allCases {
            XCTAssertNotNil(bundle.url(forResource: "模板-" + style.rawValue, withExtension: "md"))
            let doc = Reports.build(.init(style: style, date: monday), from: l, now: tuesday, bundle: bundle)
            XCTAssertFalse(doc.markdown.contains("私人"))
            XCTAssertFalse(doc.markdown.contains("{{"))
            XCTAssertEqual(doc.total, 5)
            XCTAssertEqual(doc.done, 2)
            let filtered = Reports.build(
                .init(style: style, date: monday, tag: work, notes: true), from: l, now: tuesday, bundle: bundle)
            XCTAssertEqual(filtered.total, 1)
            XCTAssertTrue(filtered.markdown.contains("私人1 {{日期范围}}"))
            XCTAssertEqual(filtered.sections.last?.lines.count, 2)
        }
    }
    func testFileEncodingAndBoundaries() throws {
        var l = Library()
        let body = "中文 🍃\r\n**保留格式**\n{{今日完成}}"
        try l.upsert(Note(body: body), at: monday)
        try l.upsert(Note(body: "明天"), at: tuesday)
        try l.upsert(
            Plan(
                title: "[甲]", day: Days.key(monday), mode: .milestones,
                steps: [Step(title: "已完成", completed: monday), Step(title: "待办")]), at: monday)
        let batch = ExportBatch(data: l, from: monday, through: monday, plans: true, notes: true)
        XCTAssertEqual(batch.notes.count, 1)
        let text = batch.document(in: l)
        XCTAssertTrue(text.contains("- [x] 已完成") && text.contains("50%") && text.contains("\\[甲\\]"))
        XCTAssertFalse(Markdown.filename("../a:b").contains("/"))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        try Markdown.write(text, to: url)
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(saved.contains("中文 🍃\n**保留格式**"))
        XCTAssertFalse(saved.contains("明天"))
        XCTAssertTrue(ExportBatch(data: l, from: tuesday, through: monday, plans: true, notes: true).empty)
    }
}
