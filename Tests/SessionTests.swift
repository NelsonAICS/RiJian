import XCTest

final class SessionTests: XCTestCase {
    @MainActor
    private func session() throws -> Session {
        let defaults = UserDefaults(suiteName: "tests.rijian.session")!
        defaults.removePersistentDomain(forName: "tests.rijian.session")
        return try Session(RecordStore(memory: true), prefs: defaults)
    }

    @MainActor func testQuickAddAndFilter() async throws {
        let s = try session()
        s.filter = s.data.tags.first?.id
        s.day = Days.read("2026-12-20")
        s.quick = "  快速添加  "
        s.addQuick()
        s.addQuick()
        XCTAssertEqual(s.data.plans.count, 1)
        XCTAssertEqual(s.data.plans.first?.tags.first, s.filter)
        XCTAssertEqual(s.data.plans.first?.day, "2026-12-20")
        XCTAssertEqual(s.data.plans.first?.title, "快速添加")
        XCTAssertTrue(s.quick.isEmpty)
    }
    @MainActor func testAppearanceChangesAreAppliedAndRestored() async throws {
        let s = try session()
        let defaults = UserDefaults(suiteName: "tests.rijian.session")!
        var applied: [Theme] = []
        s.colorAction = { applied.append($0) }
        XCTAssertEqual(s.theme, .system)
        for theme in [Theme.dark, .light, .system] {
            s.theme = theme
            XCTAssertEqual(applied.last, theme)
            XCTAssertEqual(Session(s.store, prefs: defaults).theme, theme)
        }
        XCTAssertEqual(applied, [.dark, .light, .system])
    }
    @MainActor func testDraftRecoveryAndCommit() async throws {
        let s = try session()
        s.editNote()
        s.note.body = "未提交的笔记"
        s.cursor = 2
        try await Task.sleep(for: .milliseconds(750))
        XCTAssertTrue(s.draftSaved)
        XCTAssertTrue(s.data.notes.isEmpty)
        let reopened = Session(s.store, prefs: UserDefaults(suiteName: "tests.rijian.session")!)
        XCTAssertEqual(reopened.cursor, 2)
        XCTAssertEqual(reopened.page, .note)
        XCTAssertEqual(reopened.note.body, "未提交的笔记")
        reopened.saveEditor()
        XCTAssertNil(reopened.store.library.draft)
        XCTAssertEqual(reopened.data.notes.first?.body, "未提交的笔记")
    }
    @MainActor func testCancelAndDelete() async throws {
        let s = try session()
        s.quick = "保留标题"
        s.addQuick()
        s.edit(s.data.plans.first)
        s.plan.title = "临时修改"
        XCTAssertTrue(s.flush())
        s.goBack()
        let confirm = s.question?.confirm
        s.question = nil
        confirm?()
        XCTAssertNil(s.data.draft)
        XCTAssertEqual(s.data.plans.first?.title, "保留标题")
        s.edit(s.data.plans.first)
        s.deleteCurrent()
        s.question?.confirm()
        XCTAssertTrue(s.data.plans.isEmpty)
        XCTAssertTrue(s.data.events.isEmpty)
    }
    @MainActor func testReportEditingRequiresConfirmation() async throws {
        let s = try session()
        s.quick = "日报测试"
        s.addQuick()
        s.generate(.init())
        s.reportText = "修订"
        s.generate(.init(style: .weekly))
        XCTAssertNotNil(s.question)
        XCTAssertEqual(s.reportText, "修订")
        s.question?.confirm()
        XCTAssertTrue(s.reportText.contains("每周回顾"))
    }
    @MainActor func testUndoCompletionPreservesStepsAndMove() async throws {
        let s = try session()
        let p = Plan(title: "计划", mode: .milestones, steps: [Step(title: "一", completed: .now), Step(title: "二")])
        XCTAssertTrue(s.mutate({ try $0.upsert(p) }))
        s.toggle(p)
        s.question?.confirm()
        XCTAssertEqual(s.data.plans.first?.progress, 100)
        s.undoAction?()
        XCTAssertEqual(s.data.plans.first?.progress, 50)
        s.move(s.data.plans[0], to: Days.add(1, to: s.today))
        XCTAssertNotEqual(s.data.plans.first?.day, p.day)
        s.undoAction?()
        XCTAssertEqual(s.data.plans.first?.day, p.day)
    }
}

extension SessionTests {
    @MainActor func testMoveYesterdayInBatchPreservesDetailsAndUndo() async throws {
        let s = try session()
        let yesterday = Days.add(-1, to: s.today)
        let key = Days.key(yesterday)
        let target = Days.add(43, to: s.today)
        let tag = s.data.tags[0].id
        let task = Plan(
            title: "交稿", memo: "保留原备注", day: key, minute: 700, tags: [tag], mode: .milestones,
            steps: [Step(title: "初稿", completed: yesterday), Step(title: "校对")])
        let manual = Plan(title: "复习", day: key, mode: .manual, manual: 40)
        let skip = Plan(title: "留在昨天", day: key)
        let habit = Plan(title: "每日阅读", day: key, checkIns: [])
        let deadline = Plan(title: "跨日任务", day: key, endDay: Days.key(target))
        let done = Plan(title: "已完成", day: key, completed: yesterday)
        XCTAssertTrue(
            s.mutate { data in
                for p in [task, manual, skip, habit, deadline, done] { try data.upsert(p, at: yesterday) }
            })
        let candidates = s.data.unfinishedDaily(on: yesterday)
        XCTAssertEqual(Set(candidates.map(\.id)), [task.id, manual.id, skip.id])
        XCTAssertEqual(s.data.unfinishedDaily(on: yesterday, tag: tag).map(\.id), [task.id])
        s.beginMove(candidates)
        XCTAssertEqual(s.moveTarget, s.today)
        XCTAssertEqual(s.page, .move)
        s.move([task.id, manual.id, habit.id, deadline.id], to: target)
        XCTAssertEqual(s.day, target)
        XCTAssertEqual(s.page, .home)
        XCTAssertEqual(s.data.plans.count, 6)
        XCTAssertEqual(s.data.unfinishedDaily(on: yesterday).map(\.id), [skip.id])
        let moved = try XCTUnwrap(s.data.plans.first { $0.id == task.id })
        XCTAssertEqual(moved.day, Days.key(target))
        XCTAssertEqual(moved.memo, task.memo)
        XCTAssertEqual(moved.minute, task.minute)
        XCTAssertEqual(moved.tags, task.tags)
        XCTAssertEqual(moved.steps, task.steps)
        XCTAssertEqual(moved.created, yesterday)
        XCTAssertEqual(moved.progress, 50)
        XCTAssertEqual(s.data.plans.first { $0.id == manual.id }?.progress, 40)
        XCTAssertTrue(s.data.plans.filter { ![manual.id, task.id].contains($0.id) }.allSatisfy { $0.day == key })
        s.undoAction?()
        XCTAssertEqual(s.day, s.today)
        XCTAssertTrue(s.data.plans.allSatisfy { $0.day == key })
    }

    @MainActor func testCheckInAndUndoKeepOtherDates() async throws {
        let s = try session()
        s.push(.persistent)
        s.editPersistent(.habit)
        s.plan.title = "早起"
        let yesterday = Days.add(-1, to: s.today)
        s.plan.day = Days.key(yesterday)
        s.saveEditor()
        XCTAssertEqual(s.page, .persistent)
        let p = try XCTUnwrap(s.data.plans.first)
        XCTAssertEqual(p.kind, .habit)
        s.checkIn(p, on: yesterday)
        s.checkIn(p, on: s.today)
        XCTAssertEqual(s.data.plans.first?.checkIns?.count, 2)
        s.undoAction?()
        XCTAssertEqual(s.data.plans.first?.checkIns, [Days.key(yesterday)])
        s.checkIn(p, on: Days.add(1, to: s.today))
        XCTAssertNotNil(s.error)
        XCTAssertEqual(s.data.plans.first?.checkIns, [Days.key(yesterday)])
    }
}
