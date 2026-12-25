import Foundation
import Testing
@testable import DiskLensCore

/// Pasta temporária própria de cada teste: nunca arquivos reais da pessoa.
private func withTemporaryFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("disk-lens-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

private func group(_ name: String, _ count: Int, to place: String?, _ targets: [OrganizeGroup.Target] = [], gb: Double = 1,
                   locked: Bool = false, decision: Decision = .move) -> OrganizeGroup {
    OrganizeGroup(id: name, name: name, count: count, bytes: Int64(gb * 1e9), symbol: "doc", hue: .blue, destination: place, targets: targets,
                  isLocked: locked, decision: decision)
}

@Suite struct AcessoTotalAoDisco {
    @Test func liberadoQuandoUmArquivoAbre() throws {
        try withTemporaryFolder { folder in
            let file = folder.appendingPathComponent("a"); try Data().write(to: file)
            #expect(FullDiskAccessChecker(probes: [folder.appendingPathComponent("falta"), file]).check() == .granted)
        }
    }

    @Test func bloqueadoQuandoOSistemaNega() throws {
        try withTemporaryFolder { folder in
            let file = folder.appendingPathComponent("a"); try Data().write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            #expect(FullDiskAccessChecker(probes: [file]).check() == .denied)
        }
    }

    @Test func semRespostaQuandoNadaExiste() throws {
        try withTemporaryFolder { #expect(FullDiskAccessChecker(probes: [$0.appendingPathComponent("falta")]).check() == .unknown) }
    }
}

@Suite struct Organizar {
    @Test func somaDestinosIguais() {
        let summary = OrganizeSummary([
            group("PDFs", 96, to: "Documentos", [.init(folder: "Faculdade", count: 66, isNew: false), .init(folder: "Recibos", count: 30, isNew: true)]),
            group("Textos", 30, to: "Documentos", [.init(folder: "Faculdade", count: 30, isNew: false)]),
            group("Instaladores", 27, to: nil, gb: 11.3, decision: .trash),
        ])
        #expect(summary.destinations.count == 1)
        #expect(summary.destinations[0].targets.first { $0.folder == "Faculdade" }?.count == 96)
        #expect(summary.moveCount == 126)
        #expect(summary.text == "126 para mover, 11,3 GB para a Lixeira")
    }

    @Test func pastaDeAppNaoSaiDoLugar() {
        var locked = group("GitHub", 8, to: "Documentos", [.init(folder: "Código", count: 8, isNew: true)], locked: true)
        locked.decide(.move); locked.decide(.trash)
        #expect(locked.decision == .keep)
        #expect(OrganizeSummary([locked]).isEmpty)
    }

    @Test func semDestinoNaoPodeMover() {
        var zip = group("Compactados", 22, to: nil, decision: .keep)
        zip.decide(.move)
        #expect(zip.decision == .keep)
        zip.decide(.trash)
        #expect(zip.decision == .trash)
    }
}

@Suite struct EscolherItens {
    private var item: Suggestion {
        Suggestion(id: "organizar-Downloads", kind: .move, title: "Arrumar", reason: "", changes: ["a", "b", "c"].map { ChangeRequest(source: "/ana/Downloads/\($0).pdf", modified: 7, folder: "/ana/Documents/PDFs", bytes: 10) })
    }
    private func names(_ item: Suggestion) -> [String] { item.selected.map { String($0.source.dropFirst(15).prefix(1)) } }

    @Test func marcarUmDeixaOsOutrosDeFora() {
        var item = item
        #expect(names(item).isEmpty)
        item.pick("/ana/Downloads/b.pdf", true)
        #expect(item.isOn && names(item) == ["b"])
        item.pick("/ana/Downloads/b.pdf", false)
        #expect(!item.isOn && names(item).isEmpty)
        item.isOn = true
        #expect(names(item) == ["a", "b", "c"]) // a caixa da sugestão marca todos
        item.pick("/ana/Downloads/a.pdf", false); item.pick("/outro", true)
        #expect(item.isOn && names(item) == ["b", "c"])
        item.isOn = false; item.isOn = true
        #expect(names(item).count == 3)
    }

    @Test func itemNovoNuncaEntraMarcado() {
        var item = item
        item.pickOnly(["/ana/Downloads/a.pdf", "/ana/Downloads/que saiu.pdf"])
        #expect(names(item) == ["a"])
        #expect(item.without(["/ana/Downloads/b.pdf"]).map(names) == ["a"])
        #expect(item.without(["/ana/Downloads/a.pdf"])?.isOn == false) // sobrou só o que não estava marcado
    }

    @Test func trocaODestinoSoDosEscolhidos() {
        var item = item
        item.send(["/ana/Downloads/a.pdf"], to: "/ana/Documents/Escola")
        #expect(item.changes.map(\.folder) == ["/ana/Documents/Escola", "/ana/Documents/PDFs", "/ana/Documents/PDFs"] && item.changes[0].modified == 7 && item.changes[0].bytes == 10)
        var fresh = self.item
        fresh.keepDestinations(of: item)
        #expect(fresh.changes == item.changes && item.without(["/ana/Downloads/b.pdf"])?.changes[0].folder == "/ana/Documents/Escola")
        var trash = Suggestion(id: "x", kind: .trash, title: "", reason: "", changes: [ChangeRequest(source: "/ana/x")])
        trash.send(["/ana/x"], to: "/ana/Documents/Escola")
        #expect(trash.changes[0].folder == nil)
    }

    @Test func destinoSoEmLugarPrincipalENomeValido() {
        #expect(Destination(place: "Documentos", folder: " Escola ")?.path(in: "/ana") == "/ana/Documents/Escola")
        #expect(Destination(path: "/ana/Desktop/Fotos", home: "/ana")?.text == "Mesa › Fotos")
        for name in ["", ".oculta", "a/b", "a:b", "GitHub", "Steam", "x\ny", String(repeating: "a", count: 61)] { #expect(Destination(place: "Documentos", folder: name) == nil, "\(name)") }
        #expect(Destination(place: "Apps", folder: "x") == nil && Destination(path: "/ana/Library/x", home: "/ana") == nil && Destination(path: "/ana/Documents/a/b", home: "/ana") == nil)
    }
}

@Test func tamanhoEmPortugues() {
    #expect(ByteText.gigabytes(84_600_000_000) == "84,6 GB")
    #expect(ByteText.count(1_122_000) == "1.122.000")
}
