import Foundation
import Testing
@testable import DiskLensCore

/// Uma pasta pessoal de mentira, com Lixeira de mentira. Nada fora da pasta temporária é tocado.
private struct Home {
    let path: String, store: ChangeStore, url: URL
    var bin: String { path + "/.Lixeira" }

    func executor(running: Set<String> = [], trash: (@Sendable (String) throws -> String)? = nil) -> ChangeExecutor {
        let bin = bin
        return ChangeExecutor(safety: SafetyGuard(home: path, runningApps: running), store: store, trash: trash ?? { source in
            let place = bin + "/" + (source as NSString).lastPathComponent
            try FileManager.default.moveItem(atPath: source, toPath: place)
            return place
        })
    }
    func add(_ name: String, _ text: String = "conteúdo") throws -> ChangeRequest {
        let file = path + "/" + name
        try FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: file))
        return ChangeRequest(source: file, modified: Int64(SafetyGuard.facts(file)!.0.st_mtimespec.tv_sec), folder: path + "/Documents/PDFs")
    }
    func read(_ name: String) -> String? { try? String(contentsOfFile: path + "/" + name, encoding: .utf8) }
    func has(_ name: String) -> Bool { SafetyGuard.facts(path + "/" + name) != nil }
}

private func withHome(_ body: (Home) throws -> Void) throws {
    try withTree { folder in
        let pointer = try #require(realpath(folder.path, nil)); defer { free(pointer) }
        let path = String(cString: pointer) + "/ana"
        for name in ["Documents", "Downloads", "Movies", "Library/Caches", ".Lixeira"] { try FileManager.default.createDirectory(atPath: path + "/" + name, withIntermediateDirectories: true) }
        try body(Home(path: path, store: ChangeStore(path: path + "/historico.sqlite"), url: folder))
    }
}

@Suite struct Mudancas {
    @Test func moveEReverte() throws {
        try withHome { home in
            let request = try home.add("Downloads/nota.pdf", "original")
            let record = try home.executor().run(.move, title: "Arrumar", [request])
            #expect(record.count(.done) == 1 && home.read("Documents/PDFs/nota.pdf") == "original" && !home.has("Downloads/nota.pdf"))
            let undone = try home.executor().undo(record.id)
            #expect(undone.count(.undone) == 1 && home.read("Downloads/nota.pdf") == "original")
            #expect(!home.has("Documents/PDFs")) // a pasta criada pelo app some, porque ficou vazia
        }
    }

    @Test func nuncaSobrescreve() throws {
        try withHome { home in
            _ = try home.add("Documents/PDFs/nota.pdf", "já estava aqui")
            let record = try home.executor().run(.move, title: "", [try home.add("Downloads/nota.pdf", "novo")])
            #expect(home.read("Documents/PDFs/nota.pdf") == "já estava aqui" && home.read("Documents/PDFs/nota 2.pdf") == "novo")
            // e a volta também não
            _ = try home.add("Downloads/nota.pdf", "terceiro")
            let undone = try home.executor().undo(record.id)
            #expect(undone.items[0].status == .done && undone.items[0].note == "Já existe outro item no lugar de origem")
            #expect(home.read("Downloads/nota.pdf") == "terceiro" && home.read("Documents/PDFs/nota 2.pdf") == "novo")
        }
    }

    @Test func reverterNaoApagaPastaComOutrosArquivos() throws {
        try withHome { home in
            let record = try home.executor().run(.move, title: "", [try home.add("Downloads/a.pdf")])
            _ = try home.add("Documents/PDFs/meu.pdf")
            try home.executor().undo(record.id)
            #expect(home.has("Documents/PDFs/meu.pdf") && home.has("Downloads/a.pdf"))
        }
    }

    @Test func lixeiraEReversao() throws {
        try withHome { home in
            _ = try home.add("Documents/GitHub/site/node_modules/x/a.js", "x")
            let folder = ChangeRequest(source: home.path + "/Documents/GitHub/site/node_modules")
            let record = try home.executor().run(.trash, title: "Sobras", [folder])
            #expect(record.count(.done) == 1 && !home.has("Documents/GitHub/site/node_modules"))
            try home.executor().undo(record.id)
            #expect(home.read("Documents/GitHub/site/node_modules/x/a.js") == "x")
        }
    }

    @Test func lixeiraEsvaziadaExplicaEContinua() throws {
        try withHome { home in
            let record = try home.executor().run(.trash, title: "", [try home.add("Downloads/a.dmg"), try home.add("Downloads/b.dmg")])
            try FileManager.default.removeItem(atPath: home.bin + "/a.dmg")
            let undone = try home.executor().undo(record.id)
            #expect(undone.items[0].note == "Não está mais na Lixeira" && undone.items[1].status == .undone)
            #expect(home.has("Downloads/b.dmg"))
        }
    }

    @Test func umaFalhaNaoParaAsOutras() throws {
        try withHome { home in
            let executor = home.executor { source in
                if source.hasSuffix("b.dmg") { throw CocoaError(.fileWriteNoPermission) }
                let place = home.bin + "/" + (source as NSString).lastPathComponent
                try FileManager.default.moveItem(atPath: source, toPath: place); return place
            }
            let record = try executor.run(.trash, title: "", try ["a", "b", "c"].map { try home.add("Downloads/\($0).dmg") })
            #expect(record.items.map(\.status) == [.done, .skipped, .done] && record.items[1].note == "O macOS não deixou")
            #expect(home.has("Downloads/b.dmg"))
        }
    }

    @Test func historicoSobreviveAReabrir() throws {
        try withHome { home in
            let record = try home.executor().run(.move, title: "Arrumar Downloads", [try home.add("Downloads/a.pdf")])
            let other = try ChangeStore(path: home.path + "/historico.sqlite"), saved = try #require(try other.record(record.id))
            #expect(saved.title == "Arrumar Downloads" && saved.items == record.items && saved.createdFolders == record.createdFolders && saved.canUndo)
        }
    }

    @Test func quedaNoMeioERecuperada() throws {
        try withHome { home in
            let first = try home.add("Downloads/a.pdf"), second = try home.add("Downloads/b.pdf"), place = home.path + "/Documents/a.pdf"
            var record = ChangeRecord(id: "x", kind: .move, title: "", date: .now, author: .person, items: [.init(position: 0, source: first.source, bytes: 1), .init(position: 1, source: second.source, bytes: 1)])
            try home.store.insert(record)
            record.items[0].file = SafetyGuard.facts(first.source)!.1.file; record.items[0].result = place
            try home.store.update("x", record.items[0])
            try FileManager.default.moveItem(atPath: first.source, toPath: place) // e o app "cai" antes de gravar que deu certo
            let saved = try #require(try ChangeStore(path: home.path + "/historico.sqlite").record("x"))
            #expect(saved.items.map(\.status) == [.done, .skipped] && saved.items[1].note == "O app parou antes deste item")
        }
    }
}

@Suite struct Travas {
    private func problem(_ home: Home, _ path: String, _ kind: ChangeKind = .trash, folder: String? = nil, running: Set<String> = []) -> String? {
        SafetyGuard(home: home.path, runningApps: running).problem(ChangeRequest(source: path.hasPrefix("/") ? path : home.path + "/" + path, folder: folder), kind)
    }

    @Test func recusaOQueNaoPodeSerTocado() throws {
        try withHome { home in
            _ = try home.add(".ssh/chave"); _ = try home.add("Library/Mail/x"); _ = try home.add("Documents/GitHub/a"); _ = try home.add("Documents/meu/.git/HEAD")
            _ = try home.add("Library/Caches/com.apple.x/a"); _ = try home.add("Pictures/Fotos.photoslibrary/a")
            for path in ["/etc/hosts", "/", home.path, home.path + "/Documents/../../outro", "Documents", "Library", "Library/Caches", ".ssh/chave", "Library/Mail/x", "Library/Caches/com.apple.x",
                         "Documents/GitHub", "Documents/meu", "Pictures/Fotos.photoslibrary", "Downloads/nao-existe"] {
                #expect(problem(home, path) != nil, "deveria recusar \(path)")
            }
        }
    }

    @Test func recusaAtalhos() throws {
        try withHome { home in
            _ = try home.add("Documents/real/a.txt")
            try FileManager.default.createSymbolicLink(atPath: home.path + "/Downloads/atalho", withDestinationPath: home.path + "/Documents/real")
            #expect(problem(home, "Downloads/atalho") == "É um atalho ou item especial")
            #expect(problem(home, "Downloads/atalho/a.txt") == "O caminho passa por um atalho")
        }
    }

    @Test func recusaArquivoQueMudou() throws {
        try withHome { home in
            let old = try home.add("Downloads/a.pdf")
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(500)], ofItemAtPath: old.source)
            let record = try home.executor().run(.move, title: "", [old])
            #expect(record.items[0].note == "Mudou depois da análise" && home.has("Downloads/a.pdf"))
        }
    }

    @Test func recusaArquivoBloqueado() throws {
        try withHome { home in
            let file = try home.add("Downloads/a.pdf").source
            #expect(chflags(file, UInt32(UF_IMMUTABLE)) == 0); defer { chflags(file, 0) }
            #expect(problem(home, file) == "Está bloqueado no Finder ou pelo macOS")
        }
    }

    @Test func cacheDeAppAbertoFica() throws {
        try withHome { home in
            _ = try home.add("Library/Caches/com.exemplo.editor/a"); _ = try home.add("Library/Caches/Google/a")
            #expect(problem(home, "Library/Caches/com.exemplo.editor") == nil)
            #expect(problem(home, "Library/Caches/com.exemplo.editor", running: ["com.exemplo.editor"]) == "O app está aberto")
            #expect(problem(home, "Library/Caches/Google", running: ["com.google.chrome"]) == "O app está aberto")
        }
    }

    @Test func destinoSoNasPastasPrincipais() throws {
        try withHome { home in
            let file = try home.add("Downloads/a.pdf").source
            #expect(problem(home, file, .move, folder: home.path + "/Documents/PDFs") == nil)
            for folder in ["/tmp/x", home.path + "/Library/x", home.path + "/.ssh/x", home.path + "/Documents", home.path + "/Documents/../Library/x"] {
                #expect(problem(home, file, .move, folder: folder) == "O destino não é válido", "deveria recusar \(folder)")
            }
        }
    }

    @Test func destinoNuncaEPastaDeAppOuProjeto() throws {
        try withHome { home in
            let file = try home.add("Downloads/a.pdf").source
            _ = try home.add("Documents/site/.git/config")
            for folder in ["GitHub", "site"] { #expect(problem(home, file, .move, folder: home.path + "/Documents/" + folder) == "A pasta de destino é de um app ou projeto") }
        }
    }

    @Test func nomeParecidoNaoViraPastaDeApp() {
        #expect(FolderKnowledge.facts(name: "community", isProject: false, symbol: "").movable)
        #expect(FolderKnowledge.facts(name: "Lógica de programação", isProject: false, symbol: "").movable)
        #expect(!FolderKnowledge.facts(name: "GitHub", isProject: false, symbol: "").movable)
        #expect(!FolderKnowledge.facts(name: "Fototeca do Photo Booth", isProject: false, symbol: "").movable)
    }
}
