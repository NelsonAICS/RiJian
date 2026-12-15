import XCTest

final class StoreTests: XCTestCase {
    @MainActor func testWriteAndReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.store")
        let store = try RecordStore(url: url)
        var l = store.library
        XCTAssertEqual(l.tags.count, 6)
        try l.upsert(Plan(title: "第一项"))
        try l.upsert(Note(body: "内容"))
        l.draft = .note(Note(body: "光标"), 2)
        l.quick = "待添加"
        try store.save(l)
        XCTAssertEqual(try RecordStore(url: url).library, l)
        let id = l.plans[0].id
        l.delete(id)
        l.draft = nil
        l.tags = []
        try store.save(l)
        XCTAssertEqual(try RecordStore(url: url).library, l)
    }
}
