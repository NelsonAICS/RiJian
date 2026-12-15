import Foundation
import SwiftData

// Each change updates only its own value records in a single SwiftData transaction.
// The payload version is independent of the physical store schema.
enum SchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Record.self] }

    @Model final class Record {
        @Attribute(.unique) var key: String
        var version: Int
        var data: Data
        init(_ key: String, _ data: Data) {
            self.key = key
            self.version = 1
            self.data = data
        }
    }
}

@MainActor
final class RecordStore {
    private typealias Row = SchemaV1.Record
    private let context: ModelContext
    private var rows: [String: Row] = [:]
    private let encoder = JSONEncoder()
    private(set) var library = Library()

    init(memory: Bool = false, url: URL? = nil) throws {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let config =
            url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration("RiJian", schema: schema, isStoredInMemoryOnly: memory, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        context.autosaveEnabled = false
        let decoder = JSONDecoder()
        let stored = try context.fetch(FetchDescriptor<Row>())
        if stored.isEmpty {
            try write(library.tags, key: "tags")
            try context.save()
            return
        }
        for row in stored {
            guard row.version == 1 else { throw InputIssue("数据版本较新，请使用新版日笺打开。") }
            rows[row.key] = row
            switch row.key.split(separator: "/").first {
            case "tags": library.tags = try decoder.decode([Tag].self, from: row.data)
            case "plan": library.plans.append(try decoder.decode(Plan.self, from: row.data))
            case "note": library.notes.append(try decoder.decode(Note.self, from: row.data))
            case "event": library.events.append(try decoder.decode(PlanEvent.self, from: row.data))
            case "draft": library.draft = try decoder.decode(Draft.self, from: row.data)
            case "quick": library.quick = try decoder.decode(String.self, from: row.data)
            default: throw InputIssue("存储格式不兼容，原始数据已保留。")
            }
        }
        guard rows["tags"] != nil else { throw InputIssue("标签索引损坏，原始数据已保留。") }
        library.events.sort { $0.sequence < $1.sequence }
    }

    private func write<T: Encodable>(_ value: T, key: String) throws {
        let bytes = try encoder.encode(value)
        if let row = rows[key] {
            row.data = bytes
        } else {
            let row = Row(key, bytes)
            context.insert(row)
            rows[key] = row
        }
    }

    private func remove(_ key: String) {
        if let row = rows.removeValue(forKey: key) { context.delete(row) }
    }

    private func sync<T: Encodable & Identifiable & Equatable>(_ prefix: String, old: [T], new: [T]) throws
    where T.ID == UUID {
        guard old != new else { return }
        var index = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        for v in new where index.removeValue(forKey: v.id) != v {
            try write(v, key: prefix + "/" + v.id.uuidString)
        }
        for id in index.keys { remove(prefix + "/" + id.uuidString) }
    }

    func save(_ next: Library) throws {
        let existing = rows
        do {
            if library.tags != next.tags { try write(next.tags, key: "tags") }
            try sync("plan", old: library.plans, new: next.plans)
            try sync("note", old: library.notes, new: next.notes)
            try sync("event", old: library.events, new: next.events)
            if library.draft != next.draft {
                if let draft = next.draft { try write(draft, key: "draft") } else { remove("draft") }
            }
            if library.quick != next.quick { try write(next.quick, key: "quick") }
            if context.hasChanges { try context.save() }
            library = next
        } catch {
            context.rollback()
            rows = existing
            throw error
        }
    }
}
