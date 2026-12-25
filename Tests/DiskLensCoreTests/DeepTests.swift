import Darwin
import Foundation
import Testing
@testable import DiskLensCore

private func withPlace(_ body: (String) throws -> Void) throws {
    try withTree { folder in
        let pointer = try #require(realpath(folder.path, nil)); defer { free(pointer) }
        let home = String(cString: pointer) + "/ana"
        for name in ["Documents", "Downloads", "Movies"] { try FileManager.default.createDirectory(atPath: home + "/" + name, withIntermediateDirectories: true) }
        try body(home)
    }
}
private func put(_ path: String, _ byte: UInt8, _ size: Int = 200_000, days: Int = 0, change: Int? = nil) throws {
    try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    var data = Data(repeating: byte, count: size)
    if let change { data[change] = 255 }
    try data.write(to: URL(fileURLWithPath: path))
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 - Double(days) * 86400)], ofItemAtPath: path)
}
private func run(_ home: String, _ folders: [String], loose: [String] = [], text: Bool = false, _ preferences: TagPreferences = .init()) -> DeepAnalyzer.Result {
    var options = DeepAnalyzer.Options(); options.folders = Set(folders.map { home + "/" + $0 }); options.loose = Set(loose.map { home + "/" + $0 }); options.findsCopies = !text; options.readsText = text
    return DeepAnalyzer(options, home: home, preferences: preferences).run()
}

@Suite struct AnaliseProfunda {
    @Test func achaIguaisEEscolheAQueFica() throws {
        try withPlace { home in
            try put(home + "/Documents/Escola/lista.pdf", 1); try put(home + "/Downloads/lista (1).pdf", 1, days: 9); try put(home + "/Downloads/lista.pdf", 1, days: 9)
            try put(home + "/Documents/Escola/outra.pdf", 2); try put(home + "/Documents/Escola/quase.pdf", 1, change: 100_000) // só o meio é diferente
            try put(home + "/Documents/pequeno.txt", 3, 100); try put(home + "/Documents/pequeno 2.txt", 3, 100)
            let result = run(home, ["Documents", "Downloads"])
            #expect(result.copies.count == 1 && result.copies.first?.keep.path == home + "/Documents/Escola/lista.pdf")
            #expect(result.copies.first?.others.map(\.path) == [home + "/Downloads/lista.pdf", home + "/Downloads/lista (1).pdf"] && result.freeableBytes > 390_000)
            let item = try #require(result.suggestions { _ in [] }.first)
            #expect(item.kind == .trash && !item.isOn && item.isExtra && item.changes.allSatisfy { $0.twin?.path == home + "/Documents/Escola/lista.pdf" })
        }
    }

    @Test func soLeAsPastasEscolhidas() throws {
        try withPlace { home in
            for name in ["Documents/a/x.bin", "Documents/b/x.bin", "Documents/site/.git/x.bin", "Documents/site/x.bin", "Documents/Steam/x.bin", "Documents/a/.oculta/x.bin", "Documents/a/node_modules/x.bin", "Movies/solto.bin", "Movies/pasta/x.bin"] { try put(home + "/" + name, 1) }
            #expect(run(home, ["Documents/a"]).files == 1)
            #expect(run(home, ["Documents"]).files == 2) // projeto, app, escondida e dependências ficam de fora
            #expect(run(home, [], loose: ["Movies"]).files == 1)
            #expect(run(home, ["Documents/site", "Documents/Steam", "Library", "Documents/../Movies", "nada"]).files == 0)
            try FileManager.default.createSymbolicLink(atPath: home + "/Documents/atalho", withDestinationPath: home + "/Movies")
            #expect(run(home, ["Documents/atalho"]).files == 0 && run(home, ["Documents"]).files == 2)
        }
    }

    @Test func hardLinkNaoECopiaECloneNaoLiberaEspaco() throws {
        try withPlace { home in
            let file = home + "/Documents/a.bin"
            try put(file, 1)
            #expect(link(file, home + "/Documents/b.bin") == 0)
            #expect(run(home, ["Documents"]).copies.isEmpty)
            #expect(clonefile(file, home + "/Documents/clone.bin", 0) == 0)
            let result = run(home, ["Documents"])
            #expect(result.copies.count == 1 && result.copies.first?.sharesSpace.count == 1 && result.freeableBytes == 0)
            #expect(result.suggestions { _ in [] }.first?.bytes == 0)
        }
    }

    @Test func nuncaPerdeAsDuasCopias() throws {
        try withPlace { home in
            let keep = home + "/Documents/a/x.bin", copy = home + "/Downloads/x.bin"
            try put(keep, 1); try put(copy, 1)
            let request = try #require(run(home, ["Documents", "Downloads"]).suggestions { _ in [] }.first?.changes.first), safety = SafetyGuard(home: home)
            #expect(request.source == copy && safety.problem(request, .trash) == nil)
            try put(keep, 2, days: 1)
            #expect(safety.problem(request, .trash) == "A outra cópia mudou ou sumiu")
            try FileManager.default.removeItem(atPath: keep)
            #expect(safety.problem(request, .trash) == "A outra cópia mudou ou sumiu")
        }
    }

    @Test func assuntoPeloTexto() throws {
        try withPlace { home in
            func note(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: home + "/Documents/" + name)) }
            try note("a.txt", "Nota fiscal. CNPJ 00. Valor total: 10. Vencimento amanhã."); try note("b.txt", "O professor pediu a lista da disciplina para o aluno."); try note("c.txt", "Reunião da Acme. O contrato da ACME vence."); try note("d.txt", "O professor leu a nota fiscal.")
            try note("e.zip", "Nota fiscal CNPJ valor total")
            var preferences = TagPreferences(); preferences.rename([], to: "Acme", topic: nil, always: false); preferences.rename([], to: "Contas", topic: "Recibos", always: true)
            let result = run(home, ["Documents"], text: true, preferences)
            #expect(Dictionary(uniqueKeysWithValues: result.subjects.map { (($0.path as NSString).lastPathComponent, $0.tag) }) == ["a.txt": "Contas", "b.txt": "Faculdade", "c.txt": "Acme"])
            let list = result.suggestions { $0.hasSuffix("b.txt") ? ["faculdade"] : [] } // já tem a tag
            #expect(Set(list.map(\.title)) == ["Tag Contas", "Tag Acme"] && list.allSatisfy { !$0.isOn && $0.isExtra && $0.kind == .tag })
        }
    }

    @Test func cancelarNaoTrazResultadoPelaMetade() throws {
        try withPlace { home in
            try put(home + "/Documents/a.bin", 1); try put(home + "/Documents/b.bin", 1)
            var options = DeepAnalyzer.Options(); options.folders = [home + "/Documents"]
            let analyzer = DeepAnalyzer(options, home: home)
            analyzer.cancel()
            let result = analyzer.run()
            #expect(result.isCancelled && result.copies.isEmpty)
        }
    }
}
