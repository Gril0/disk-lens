import Foundation
import SQLite3

/// Histórico em SQLite. Cada passo é gravado na hora, para nada se perder se o app parar no meio.
public final class ChangeStore: @unchecked Sendable {
    public struct Problem: Error, CustomStringConvertible { public let description: String }

    private var database: OpaquePointer?
    private let lock = NSRecursiveLock()
    private static let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw problem() }
        sqlite3_busy_timeout(database, 3000)
        try run("PRAGMA journal_mode = WAL"); try run("PRAGMA synchronous = FULL"); try run("PRAGMA foreign_keys = ON")
        try run("CREATE TABLE IF NOT EXISTS change (id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, date REAL NOT NULL, author TEXT NOT NULL, folders TEXT NOT NULL DEFAULT '[]')")
        try run("""
        CREATE TABLE IF NOT EXISTS item (change TEXT NOT NULL REFERENCES change(id), position INTEGER NOT NULL, source TEXT NOT NULL, bytes INTEGER NOT NULL,
        result TEXT, file TEXT NOT NULL DEFAULT '0', status TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', PRIMARY KEY (change, position)) WITHOUT ROWID
        """)
        // coluna que veio com as tags; os históricos antigos ganham na primeira abertura
        var hasTag = false
        try query("PRAGMA table_info(item)") { if text($0, 1) == "tag" { hasTag = true } }
        if !hasTag { try run("ALTER TABLE item ADD COLUMN tag TEXT") }
        try run("CREATE TABLE IF NOT EXISTS rule (place TEXT PRIMARY KEY, kinds TEXT NOT NULL, since REAL NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS setting (name TEXT PRIMARY KEY, value TEXT NOT NULL)")
        try recover()
    }

    deinit { sqlite3_close_v2(database) }

    func insert(_ record: ChangeRecord) throws {
        try lock.withLock {
            try run("BEGIN IMMEDIATE")
            do {
                try run("INSERT INTO change (id, kind, title, date, author) VALUES (?, ?, ?, ?, ?)", [record.id, record.kind.rawValue, record.title, record.date.timeIntervalSince1970, record.author.rawValue])
                for item in record.items {
                    try run("INSERT INTO item (change, position, source, bytes, status, tag) VALUES (?, ?, ?, ?, ?, ?)", [record.id, item.position, item.source, item.bytes, item.status.rawValue, item.tag])
                }
                try run("COMMIT")
            } catch { try? run("ROLLBACK"); throw error }
        }
    }

    func update(_ id: String, _ item: ChangeRecord.Item) throws {
        try run("UPDATE item SET result = ?, file = ?, status = ?, note = ? WHERE change = ? AND position = ?",
                [item.result, String(item.file), item.status.rawValue, item.note, id, item.position])
    }

    func setFolders(_ id: String, _ folders: [String]) throws {
        try run("UPDATE change SET folders = ? WHERE id = ?", [String(decoding: try JSONEncoder().encode(folders), as: UTF8.self), id])
    }

    public func record(_ id: String) throws -> ChangeRecord? { try records().first { $0.id == id } }

    /// mais novas primeiro
    public func records() throws -> [ChangeRecord] {
        try lock.withLock {
            var items: [String: [ChangeRecord.Item]] = [:]
            try query("SELECT change, position, source, bytes, result, file, status, note, tag FROM item ORDER BY change, position") { row in
                items[text(row, 0), default: []].append(.init(position: Int(sqlite3_column_int64(row, 1)), source: text(row, 2), bytes: sqlite3_column_int64(row, 3),
                                                             tag: sqlite3_column_type(row, 8) == SQLITE_NULL ? nil : text(row, 8),
                                                             result: sqlite3_column_type(row, 4) == SQLITE_NULL ? nil : text(row, 4), file: UInt64(text(row, 5)) ?? 0,
                                                             status: .init(rawValue: text(row, 6)) ?? .skipped, note: text(row, 7)))
            }
            var list: [ChangeRecord] = []
            try query("SELECT id, kind, title, date, author, folders FROM change ORDER BY date DESC") { row in
                let id = text(row, 0)
                list.append(ChangeRecord(id: id, kind: .init(rawValue: text(row, 1)) ?? .move, title: text(row, 2), date: Date(timeIntervalSince1970: sqlite3_column_double(row, 3)),
                                         author: .init(rawValue: text(row, 4)) ?? .person, items: items[id] ?? [],
                                         createdFolders: (try? JSONDecoder().decode([String].self, from: Data(text(row, 5).utf8))) ?? []))
            }
            return list
        }
    }

    /// Itens que estavam no meio quando o app parou: olha o disco para saber como ficaram.
    private func recover() throws {
        for record in try records() {
            for var item in record.items where item.status == .pending {
                let isInPlace = item.result.map { item.file != 0 && SafetyGuard.facts($0)?.1.file == item.file } ?? false
                if isInPlace, item.tag.map({ FinderTag.has(item.source, $0) }) ?? true {
                    item.status = .done
                } else {
                    item.status = .skipped
                    item.note = SafetyGuard.facts(item.source) != nil ? "O app parou antes deste item" : "O app parou durante este item. Procure na Lixeira"
                }
                try update(record.id, item)
            }
        }
    }

    // MARK: regras

    public func rules() throws -> AutoRules {
        try lock.withLock {
            var rules = AutoRules()
            try query("SELECT place, kinds, since FROM rule ORDER BY place") { row in
                let kinds = (try? JSONDecoder().decode([String].self, from: Data(text(row, 1).utf8))) ?? []
                if let rule = AutoRule(place: text(row, 0), kinds: Set(kinds.compactMap(LooseFileSorter.Kind.init)), since: Date(timeIntervalSince1970: sqlite3_column_double(row, 2))) { rules.list.append(rule) }
            }
            try query("SELECT value FROM setting WHERE name = 'regras-pausadas'") { rules.isPaused = text($0, 0) == "1" }
            return rules
        }
    }

    /// Grava a regra que a pessoa acabou de aprovar. Só a tela de aprovação chama.
    public func approve(_ rule: AutoRule) throws {
        try run("INSERT OR REPLACE INTO rule (place, kinds, since) VALUES (?, ?, ?)",
                [rule.place, String(decoding: try JSONEncoder().encode(rule.kinds.map(\.rawValue).sorted()), as: UTF8.self), rule.since.timeIntervalSince1970])
    }

    public func turnOff(_ place: String) throws { try run("DELETE FROM rule WHERE place = ?", [place]) }
    public func setPaused(_ isPaused: Bool) throws { try run("INSERT OR REPLACE INTO setting (name, value) VALUES ('regras-pausadas', ?)", [isPaused ? "1" : "0"]) }

    /// Arquivos que o app já moveu ou que a regra já tentou mover. Se voltaram para o lugar, foi escolha da pessoa: a regra não insiste.
    func filesAlreadyHandled() throws -> Set<UInt64> {
        var files = Set<UInt64>()
        try query("SELECT i.file FROM item i JOIN change c ON c.id = i.change WHERE c.kind = 'move' AND i.file <> '0' AND (i.status <> 'skipped' OR c.author = ?)", [ChangeRecord.Author.rule.rawValue]) { row in
            if let file = UInt64(text(row, 0)) { files.insert(file) }
        }
        return files
    }

    // MARK: SQLite

    private func problem() -> Problem { Problem(description: database.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "não abriu") }
    private func text(_ row: OpaquePointer, _ column: Int32) -> String { sqlite3_column_text(row, column).map { String(cString: $0) } ?? "" }
    private func run(_ sql: String, _ values: [Any?] = []) throws { try query(sql, values) { _ in } }

    private func query(_ sql: String, _ values: [Any?] = [], _ body: (OpaquePointer) -> Void) throws {
        try lock.withLock {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw problem() }
            defer { sqlite3_finalize(statement) }
            for (index, value) in values.enumerated() {
                let position = Int32(index + 1)
                switch value {
                case let value as String: sqlite3_bind_text(statement, position, value, -1, Self.copy)
                case let value as Int: sqlite3_bind_int64(statement, position, Int64(value))
                case let value as Int64: sqlite3_bind_int64(statement, position, value)
                case let value as Double: sqlite3_bind_double(statement, position, value)
                default: sqlite3_bind_null(statement, position)
                }
            }
            while true {
                let step = sqlite3_step(statement)
                if step == SQLITE_ROW { body(statement) } else if step == SQLITE_DONE { return } else { throw problem() }
            }
        }
    }
}
