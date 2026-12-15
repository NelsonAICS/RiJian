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
