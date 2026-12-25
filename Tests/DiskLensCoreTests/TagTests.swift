import Foundation
import SQLite3
import Testing
@testable import DiskLensCore

private func withFile(_ body: (String, ChangeExecutor, ChangeStore) throws -> Void) throws {
    try withTree { folder in
        let pointer = try #require(realpath(folder.path, nil)); defer { free(pointer) }
        let home = String(cString: pointer) + "/ana"
        try FileManager.default.createDirectory(atPath: home + "/Documents/GitHub", withIntermediateDirectories: true)
        try Data("x".utf8).write(to: URL(fileURLWithPath: home + "/Documents/nota.pdf"))
        let store = try ChangeStore(path: home + "/historico.sqlite")
        try body(home, ChangeExecutor(safety: SafetyGuard(home: home), store: store, trash: { _ in throw CocoaError(.featureUnsupported) }), store)
    }
}

private func systemTags(_ path: String) throws -> [String] { try URL(fileURLWithPath: path).resourceValues(forKeys: [.tagNamesKey]).tagNames ?? [] }

@Suite struct TagsDoFinder {
    @Test func oMacOSEnxergaATag() throws {
        try withFile { home, executor, _ in
            let file = home + "/Documents/nota.pdf", folder = home + "/Documents/GitHub"
            let record = try executor.run(.tag, title: "Tag", [.init(source: file, tag: "Recibos"), .init(source: folder, tag: "Código")])
            #expect(record.count(.done) == 2) // pasta de app também recebe
            #expect(try systemTags(file) == ["Recibos"]); #expect(try systemTags(folder) == ["Código"])
            #expect(try String(contentsOfFile: file, encoding: .utf8) == "x")
        }
    }

    @Test func reverterTiraSoAQueOAppColocou() throws {
        try withFile { home, executor, _ in
            let file = home + "/Documents/nota.pdf"
            try (URL(fileURLWithPath: file) as NSURL).setResourceValue(["Minha", "Importante"], forKey: .tagNamesKey)
            let record = try executor.run(.tag, title: "", [.init(source: file, tag: "Recibos")])
            #expect(Set(FinderTag.read(file)) == ["Minha", "Importante", "Recibos"])
            let undone = try executor.undo(record.id)
            #expect(undone.count(.undone) == 1)
            #expect(try Set(systemTags(file)) == ["Minha", "Importante"])
        }
    }

    @Test func reverteATagDepoisDeAPessoaMudarOArquivo() throws {
        try withFile { home, executor, _ in
            let file = home + "/Documents/nota.pdf", moved = home + "/Documents/Escola/conta de dezembro.pdf"
            let tagged = try executor.run(.tag, title: "", [.init(source: file, tag: "Recibos")])
            try FileManager.default.createDirectory(atPath: home + "/Documents/Escola", withIntermediateDirectories: true)
            try FileManager.default.moveItem(atPath: file, toPath: moved)
            try Data("outro".utf8).write(to: URL(fileURLWithPath: file)); try FinderTag.add(file, "Recibos") // outro arquivo com o nome antigo
            #expect(try executor.undo(tagged.id).count(.undone) == 1)
            #expect(FinderTag.read(moved).isEmpty && FinderTag.read(file) == ["Recibos"])
        }
    }

    @Test func reverteATagMesmoDepoisDeMudarDePasta() throws {
        try withFile { home, executor, _ in
            let file = home + "/Documents/nota.pdf"
            let tagged = try executor.run(.tag, title: "", [.init(source: file, tag: "Recibos")])
            _ = try executor.run(.move, title: "", [.init(source: file, folder: home + "/Documents/Contas")])
            let moved = home + "/Documents/Contas/nota.pdf"
            #expect(FinderTag.read(moved) == ["Recibos"]) // a tag vai junto
            let undone = try executor.undo(tagged.id)
            #expect(undone.count(.undone) == 1 && FinderTag.read(moved).isEmpty)
        }
    }

    @Test func naoRepeteNemTomaATagDaPessoa() throws {
        try withFile { home, executor, _ in
            let file = home + "/Documents/nota.pdf"
            try (URL(fileURLWithPath: file) as NSURL).setResourceValue(["recibos"], forKey: .tagNamesKey)
            let record = try executor.run(.tag, title: "", [.init(source: file, tag: "Recibos")])
            #expect(record.items[0].note == "Já tem esta tag" && !record.canUndo && FinderTag.read(file) == ["recibos"])
        }
    }

    @Test func formatoDesconhecidoFicaComoEsta() throws {
        try withFile { home, executor, _ in
            let file = home + "/Documents/nota.pdf", odd = Array("isto não é uma lista".utf8)
            #expect(setxattr(file, "com.apple.metadata:_kMDItemUserTags", odd, odd.count, 0, 0) == 0)
            let record = try executor.run(.tag, title: "", [.init(source: file, tag: "Recibos")])
            #expect(record.count(.skipped) == 1)
            #expect(getxattr(file, "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0) == odd.count)
        }
    }

    @Test func recusaNomeELugarInvalidos() throws {
        try withFile { home, executor, _ in
            for tag in ["", "  ", "a\nb", String(repeating: "x", count: 41), " espaço "] { #expect(executor.safety.problem(.init(source: home + "/Documents/nota.pdf", tag: tag), .tag) != nil, "aceitou \(tag)") }
            for path in ["/etc/hosts", home + "/Documents", home + "/Library/x"] { #expect(executor.safety.problem(.init(source: path, tag: "Recibos"), .tag) != nil, "aceitou \(path)") }
            #expect(FinderTag.name(" Contas\u{200B} ") == "Contas")
        }
    }

    @Test func quedaNoMeioOlhaATag() throws {
        try withFile { home, _, store in
            let done = home + "/Documents/nota.pdf", other = home + "/Documents/GitHub"
            var record = ChangeRecord(id: "t", kind: .tag, title: "", date: .now, author: .person, items: [.init(position: 0, source: done, bytes: 0, tag: "Recibos"), .init(position: 1, source: other, bytes: 0, tag: "Código")])
            try store.insert(record)
            for index in 0..<2 { record.items[index].file = SafetyGuard.facts(record.items[index].source)!.1.file; record.items[index].result = record.items[index].source; try store.update("t", record.items[index]) }
            try FinderTag.add(done, "Recibos") // gravou só a primeira antes de "cair"
            #expect(try #require(try ChangeStore(path: home + "/historico.sqlite").record("t")).items.map(\.status) == [.done, .skipped])
        }
    }

    @Test func historicoAntigoGanhaAColuna() throws {
        try withTree { folder in
            let path = folder.path + "/antigo.sqlite"
            var database: OpaquePointer?
            #expect(sqlite3_open(path, &database) == SQLITE_OK)
            let old = """
            CREATE TABLE change (id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, date REAL NOT NULL, author TEXT NOT NULL, folders TEXT NOT NULL DEFAULT '[]');
            CREATE TABLE item (change TEXT NOT NULL REFERENCES change(id), position INTEGER NOT NULL, source TEXT NOT NULL, bytes INTEGER NOT NULL, result TEXT, file TEXT NOT NULL DEFAULT '0', status TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', PRIMARY KEY (change, position)) WITHOUT ROWID;
            INSERT INTO change VALUES ('v', 'move', 'Arrumar Downloads', 1, 'Você', '[]'); INSERT INTO item VALUES ('v', 0, '/a', 5, '/b', '9', 'done', '');
            """
            #expect(sqlite3_exec(database, old, nil, nil, nil) == SQLITE_OK); sqlite3_close(database)
            for _ in 0..<2 {
                let record = try #require(try ChangeStore(path: path).record("v"))
                #expect(record.title == "Arrumar Downloads" && record.items.count == 1 && record.items[0].status == .done && record.items[0].result == "/b" && record.items[0].tag == nil)
            }
        }
    }
}
