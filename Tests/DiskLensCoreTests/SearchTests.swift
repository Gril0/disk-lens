import Foundation
import Testing
@testable import DiskLensCore

private func report(_ folder: URL) -> DiskReport {
    let scan = DiskScanner(root: folder.path, looseFolders: DiskReport.looseFolders(home: "/ana")).run()
    return DiskReport(scan: scan, estimate: .init(totalBytes: 9, freeBytes: 1, items: 1), home: "/ana")
}

@Suite struct GrandesEAntigos {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let limit = DiskReport.bigFile

    /// O mapa é montado à mão: arquivo de 100 MB não precisa existir de verdade para testar a regra.
    private func result(_ files: [(path: String, bytes: Int64, days: Int)], cloud: Set<String> = [], projects: [String] = [], lastUse: [String: Int] = [:]) -> DiskReport {
        var nodes = [ScanResult.Node(name: "", parent: -1)], list: [ScanResult.File] = []
        func node(_ parts: [String]) -> Int32 {
            var current: Int32 = 0
            for part in parts { current = nodes.firstIndex { $0.parent == current && $0.name == part }.map(Int32.init) ?? { nodes.append(.init(name: part, parent: current)); return Int32(nodes.count - 1) }() }
            return current
        }
        let seconds = Int64(now.timeIntervalSince1970)
        for project in projects { _ = node(project.split(separator: "/").map(String.init) + [".git"]) }
        for file in files {
            let parts = file.path.split(separator: "/").map(String.init)
            list.append(.init(name: parts.last!, folder: node(parts.dropLast()), bytes: file.bytes, modified: seconds - Int64(file.days) * 86400, isCloudOnly: cloud.contains(file.path)))
        }
        let scan = ScanResult(root: "/", nodes: nodes, files: list, problems: [], seconds: 0, isCancelled: false)
        return DiskReport(scan: scan, estimate: .init(totalBytes: 9, freeBytes: 1, items: 1), home: "/ana", now: now, lastUse: { path in lastUse[path].map { seconds - Int64($0) * 86400 } })
    }
    private func paths(_ report: DiskReport, _ id: String) -> [String] { report.suggestions.first { $0.id == id }?.paths ?? [] }

    @Test func soSugereOGrandeQueEstaParado() {
        let report = result([("/ana/Movies/ferias/a.mov", limit, 200), ("/ana/Movies/b.mov", limit * 3, 10), ("/ana/Movies/c.mov", limit - 1, 900), ("/ana/Movies/aberto.mov", limit * 2, 900)], lastUse: ["/ana/Movies/aberto.mov": 5])
        #expect(paths(report, Suggestion.bigID) == ["/ana/Movies/ferias/a.mov"])
        #expect(report.bigFiles.map(\.name) == ["b.mov", "aberto.mov", "a.mov"])
        #expect(report.suggestions.allSatisfy { !$0.isOn } && report.cleanupBytes == 0) // arquivo da pessoa não é "limpeza"
        #expect(report.suggestions.first { $0.id == Suggestion.bigID }?.changes[0].modified == Int64(now.timeIntervalSince1970) - 200 * 86400) // a data do disco, para a conferência
    }

    @Test func appProjetoBibliotecaENuvemFicamDeFora() {
        let inside = ["/ana/Documents/Steam/x.bin", "/ana/Documents/site/dados/x.bin", "/ana/Pictures/A.photoslibrary/x.mov", "/ana/Documents/.x/x.bin", "/ana/Library/x.bin", "/ana/Movies/nuvem.mov", "/ana/outra/x.bin"]
        let report = result(inside.map { ($0, limit * 5, 900) }, cloud: ["/ana/Movies/nuvem.mov"], projects: ["/ana/Documents/site"])
        #expect(report.bigFiles.isEmpty && paths(report, Suggestion.bigID).isEmpty)
    }

    @Test func downloadsAntigosSemRepetirAsOutras() {
        let report = result([("/ana/Downloads/velho.pdf", 10, 200), ("/ana/Downloads/novo.pdf", 10, 100), ("/ana/Downloads/chegou ontem.pdf", 10, 900), ("/ana/Downloads/app.dmg", 10, 900),
                             ("/ana/Downloads/grande.zip", limit * 2, 900), ("/ana/Downloads/filme.mp4", limit * 4, 900), ("/ana/Documents/velho.pdf", 10, 900)], lastUse: ["/ana/Downloads/chegou ontem.pdf": 1])
        #expect(paths(report, Suggestion.oldID) == ["/ana/Downloads/filme.mp4", "/ana/Downloads/velho.pdf"])
        #expect(paths(report, Suggestion.bigID).isEmpty)
        let trash = report.suggestions.filter { $0.kind == .trash }.flatMap(\.paths)
        #expect(trash.count == Set(trash).count)
    }
}

@Suite struct Busca {
    @Test func achaPastasEArquivosSemAcento() throws {
        try withTree { folder in
            for path in ["ana/Documents/Matéria/Álgebra/lista.pdf", "ana/Downloads/algebra linear.pdf", "ana/Documents/site/node_modules/algebra/x.js", "ana/Documents/.oculta/algebra/x", "ana/Library/algebra/x",
                         "ana/Pictures/Minha.photoslibrary/algebra/x"] { try write(folder, path) }
            let result = report(folder)
            #expect(Set(result.search("ALGEBRA").map(\.path)) == ["/ana/Documents/Matéria/Álgebra", "/ana/Downloads/algebra linear.pdf"])
            #expect(result.search("álgebra ").count == 2 && result.search("  ").isEmpty && result.search("nada").isEmpty)
            #expect(result.search("photoslib").map(\.name) == ["Minha.photoslibrary"]) // acha a biblioteca, não entra nela
        }
    }

    @Test func chegaNaPastaAchada() throws {
        try withTree { folder in
            try write(folder, "ana/Documents/a/b/c/x.txt")
            let result = report(folder), found = try #require(result.trail(to: "/ana/Documents/a/b/c"))
            #expect(found.place == "Documentos" && found.folders.map(\.name) == ["a", "b", "c"])
            #expect(result.trail(to: "/ana/Library/a") == nil && result.trail(to: "/ana/Documents/a/sumiu") == nil)
        }
    }

    @Test func nomeIgualVemAntesESemRepetir() {
        let hits = [("/a/aulas antigas", 90), ("/a/aula", 5), ("/b/aula 2", 50), ("/a/aula", 5)].map { DiskItem(path: $0.0, isFolder: true, bytes: Int64($0.1), modified: 0) }
        #expect(DiskItem.ranked(hits, "Aula").map(\.path) == ["/a/aula", "/a/aulas antigas", "/b/aula 2"])
        #expect(DiskItem.ranked(hits, "Aula", limit: 1).count == 1)
    }

    @Test func ordenaDeQuatroJeitos() {
        func folder(_ name: String, _ bytes: Int64, _ files: Int, _ newest: Int64) -> Folder {
            Folder(id: name, name: name, origin: "", bytes: bytes, files: files, folders: 0, newest: newest, symbol: "", hue: .blue, tags: [], movable: true, note: "", cleanupBytes: 0, node: nil)
        }
        let list = [folder("Aula 10", 5, 9, 1), folder("álbum", 7, 9, 3), folder("Aula 2", 7, 1, 2)]
        #expect(FolderOrder.size.sort(list).map(\.name) == ["álbum", "Aula 2", "Aula 10"])
        #expect(FolderOrder.name.sort(list).map(\.name) == ["álbum", "Aula 2", "Aula 10"])
        #expect(FolderOrder.files.sort(list).map(\.name) == ["álbum", "Aula 10", "Aula 2"])
        #expect(FolderOrder.recent.sort(list).map(\.name) == ["álbum", "Aula 2", "Aula 10"])
    }
}
