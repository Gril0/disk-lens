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

@Suite struct RegraAutomatica {
    @Test func soRodaOndeFoiAprovada() {
        var rules = AutoRules()
        #expect(!rules.canRun(.move, in: "Downloads"))
        rules.approve("Downloads")
        #expect(rules.canRun(.move, in: "Downloads"))
        #expect(!rules.canRun(.move, in: "Mesa"))
    }

    @Test func nuncaMandaParaALixeira() {
        #expect(!AutoRules(places: ["Downloads"]).canRun(.trash, in: "Downloads"))
    }

    @Test func pausaParaTudo() {
        #expect(!AutoRules(places: ["Downloads"], isPaused: true).canRun(.move, in: "Downloads"))
    }
}

@Test func tamanhoEmPortugues() {
    #expect(ByteText.gigabytes(84_600_000_000) == "84,6 GB")
    #expect(ByteText.count(1_122_000) == "1.122.000")
}
