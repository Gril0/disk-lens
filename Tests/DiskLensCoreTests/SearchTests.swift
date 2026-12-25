import Foundation
import Testing
@testable import DiskLensCore

private func report(_ folder: URL) -> DiskReport {
    let scan = DiskScanner(root: folder.path, looseFolders: DiskReport.looseFolders(home: "/ana")).run()
    return DiskReport(scan: scan, estimate: .init(totalBytes: 9, freeBytes: 1, items: 1), home: "/ana")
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
