import Foundation
import Testing
@testable import DiskLensCore

/// Uma pasta pessoal de mentira, com a regra de Downloads aprovada há um minuto quando o teste pede.
private final class Setup: @unchecked Sendable {
    let base: URL, home: String, store: ChangeStore, executor: ChangeExecutor

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("disk-lens-\(UUID().uuidString)")
        for folder in ["Documents", "Downloads", "Movies", "Music", "Pictures", "Desktop"] {
            try FileManager.default.createDirectory(at: base.appendingPathComponent("ana/\(folder)"), withIntermediateDirectories: true)
        }
        let pointer = try #require(realpath(base.path, nil)); defer { free(pointer) }
        home = String(cString: pointer) + "/ana"
        store = try ChangeStore(path: home + "/historico.sqlite")
        executor = ChangeExecutor(safety: SafetyGuard(home: home), store: store, trash: { _ in Issue.record("a regra tentou usar a Lixeira"); throw CocoaError(.featureUnsupported) })
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func approve(_ place: String = "Downloads", _ kinds: Set<LooseFileSorter.Kind> = Set(AutoRule.kinds), since: Date = .now.addingTimeInterval(-60)) throws {
        try store.approve(#require(AutoRule(place: place, kinds: kinds, since: since)))
    }
    func write(_ path: String, _ text: String = "x") throws { try Data(text.utf8).write(to: URL(fileURLWithPath: home + "/" + path)) }
    func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home + "/" + path) }
    func organizer(isOpen: @escaping @Sendable (String) -> Bool = { _ in false }) -> AutoOrganizer { AutoOrganizer(store: store, isOpen: isOpen) }

    /// olha agora e de novo dois minutos depois
    @discardableResult
    func pass(_ organizer: AutoOrganizer) async throws -> [ChangeRecord] {
        let first = try await organizer.check(executor)
        #expect(first.records.isEmpty)
        return try await organizer.check(executor, now: .now.addingTimeInterval(120)).records
    }
}

@Suite struct RegraAutomatica {
    @Test func soRodaOndeFoiAprovada() async throws {
        let setup = try Setup()
        try setup.write("Downloads/nota fiscal.pdf"); try setup.write("Desktop/recibo.pdf")
        #expect(try await setup.pass(setup.organizer()).isEmpty) // nada ligado por padrão
        try setup.approve()
        let records = try await setup.pass(setup.organizer())
        #expect(records.count == 1 && records[0].author == .rule && records[0].count(.done) == 1)
        #expect(setup.has("Documents/Recibos/nota fiscal.pdf") && !setup.has("Downloads/nota fiscal.pdf") && setup.has("Desktop/recibo.pdf"))
    }

    @Test func oQueJaEstavaLaNaoMuda() async throws {
        let setup = try Setup()
        try setup.write("Downloads/antigo.pdf")
        try setup.approve(since: .now.addingTimeInterval(2))
        #expect(try await setup.pass(setup.organizer()).isEmpty)
        #expect(setup.has("Downloads/antigo.pdf"))
    }

    @Test func arquivoAntigoQueAcabouDeChegarENovo() async throws {
        let setup = try Setup()
        try setup.approve()
        try setup.write("velho.pdf")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_500_000_000)], ofItemAtPath: setup.home + "/velho.pdf")
        try FileManager.default.moveItem(atPath: setup.home + "/velho.pdf", toPath: setup.home + "/Downloads/velho.pdf")
        #expect(try await setup.pass(setup.organizer()).count == 1)
        #expect(setup.has("Documents/PDFs/velho.pdf"))
    }

    @Test func soOsTiposEscolhidosENuncaInstaladores() async throws {
        let setup = try Setup()
        try setup.approve("Downloads", [.pdf, .installer, .archive])
        for name in ["a.pdf", "b.mp4", "c.dmg", "d.zip", "e.xyz"] { try setup.write("Downloads/\(name)") }
        #expect(try await setup.pass(setup.organizer()).flatMap(\.items).map(\.source) == [setup.home + "/Downloads/a.pdf"])
        #expect(["b.mp4", "c.dmg", "d.zip", "e.xyz"].allSatisfy { setup.has("Downloads/\($0)") })
        #expect(AutoRule(place: "Downloads", kinds: [.installer]) == nil && AutoRule(place: "Apps", kinds: [.pdf]) == nil)
    }

    @Test func esperaTerminarDeBaixar() async throws {
        let setup = try Setup(), organizer = setup.organizer(), start = Date.now
        try setup.approve()
        try setup.write("Downloads/filme.mp4", ""); try setup.write("Downloads/video.mp4.crdownload"); try setup.write("Downloads/video.mp4"); try setup.write("Downloads/cresce.pdf")
        #expect(try await organizer.check(setup.executor, now: start).isWaiting)
        try setup.write("Downloads/cresce.pdf", "mais conteúdo") // mudou de tamanho: volta a contar do zero
        let second = try await organizer.check(setup.executor, now: start.addingTimeInterval(100))
        #expect(second.records.isEmpty && second.isWaiting)
        #expect(try await organizer.check(setup.executor, now: start.addingTimeInterval(130)).records.isEmpty)
        let last = try await organizer.check(setup.executor, now: start.addingTimeInterval(170))
        #expect(last.records.flatMap(\.items).map(\.source) == [setup.home + "/Downloads/cresce.pdf"] && last.isWaiting)
        #expect(setup.has("Downloads/filme.mp4") && setup.has("Downloads/video.mp4"))
    }

    @Test func arquivoAbertoEsperaFechar() async throws {
        let setup = try Setup()
        try setup.approve(); try setup.write("Downloads/a.pdf")
        #expect(try await setup.pass(setup.organizer(isOpen: { _ in true })).isEmpty)
        let organizer = setup.organizer(isOpen: { _ in true }); _ = try await organizer.check(setup.executor)
        #expect(try await organizer.check(setup.executor, now: .now.addingTimeInterval(120)).inUse == [setup.home + "/Downloads/a.pdf"])
        #expect(setup.has("Downloads/a.pdf"))
    }

    @Test func arquivoEmEdicaoEspera() async throws {
        let setup = try Setup(), path = setup.home + "/Downloads/relatorio.docx", now = Date.now
        try setup.write("Downloads/relatorio.docx")
        func open(_ date: Date) { var value = timespec(tv_sec: Int(date.timeIntervalSince1970), tv_nsec: 0); setxattr(path, "com.apple.lastuseddate#PS", &value, MemoryLayout<timespec>.size, 0, 0) }
        func busy(_ hours: Double, _ hasEditor: Bool) -> Bool { AutoOrganizer.isBusy(path, now: now.addingTimeInterval(hours * 3600)) { _ in hasEditor } }
        #expect(!busy(0, true)) // nunca aberto: o programa estar aberto não segura
        open(now.addingTimeInterval(-90 * 86400))
        #expect(!busy(0, true)) // aberto antes de chegar aqui também não
        open(now.addingTimeInterval(5))
        #expect(busy(0.1, false) && !busy(1, false)) // meia hora depois de abrir
        #expect(busy(7, true) && !busy(9, true)) // com o editor aberto, até 8 horas
    }

    @Test func travaDoOfficeELibreOffice() throws {
        let setup = try Setup()
        for (name, lock) in [("relatorio.docx", "~$latorio.docx"), ("a.xlsx", "~$a.xlsx"), ("nota.odt", ".~lock.nota.odt#")] {
            let path = setup.home + "/Downloads/" + name
            try setup.write("Downloads/" + name)
            #expect(!AutoOrganizer.hasLock(path))
            try setup.write("Downloads/" + lock)
            #expect(AutoOrganizer.hasLock(path) && AutoOrganizer.isBusy(path) { _ in false }, "\(name)")
        }
    }

    @Test func sabeQuandoOutroProgramaUsaOArquivo() throws {
        let setup = try Setup(), path = setup.home + "/Downloads/a.pdf"
        try setup.write("Downloads/a.pdf")
        #expect(!AutoOrganizer.isInUse(path))
        let reader = Process(), input = Pipe()
        reader.executableURL = URL(fileURLWithPath: "/bin/sh"); reader.arguments = ["-c", "exec 3<\"$0\"; echo ok; read x", path]
        let output = Pipe(); reader.standardInput = input; reader.standardOutput = output
        try reader.run(); defer { reader.terminate() }
        _ = output.fileHandleForReading.readData(ofLength: 3)
        #expect(AutoOrganizer.isInUse(path))
    }

    @Test func nuncaSobrescreve() async throws {
        let setup = try Setup()
        try setup.approve()
        try FileManager.default.createDirectory(atPath: setup.home + "/Documents/PDFs", withIntermediateDirectories: true)
        try setup.write("Documents/PDFs/a.pdf", "primeiro"); try setup.write("Downloads/a.pdf", "segundo")
        try await setup.pass(setup.organizer())
        #expect(try String(contentsOfFile: setup.home + "/Documents/PDFs/a.pdf", encoding: .utf8) == "primeiro")
        #expect(try String(contentsOfFile: setup.home + "/Documents/PDFs/a 2.pdf", encoding: .utf8) == "segundo")
    }

    @Test func oQueFoiRevertidoFicaOndeAPessoaQuis() async throws {
        let setup = try Setup()
        try setup.approve(); try setup.write("Downloads/a.pdf")
        let record = try #require(try await setup.pass(setup.organizer()).first)
        #expect(try setup.executor.undo(record.id).count(.undone) == 1)
        #expect(setup.has("Downloads/a.pdf"))
        #expect(try await setup.pass(setup.organizer()).isEmpty) // nem depois de reabrir o app
        #expect(setup.has("Downloads/a.pdf"))
    }

    @Test func pausarEDesligarValemNaHora() async throws {
        let setup = try Setup(), organizer = setup.organizer()
        try setup.approve(); try setup.write("Downloads/a.pdf")
        try setup.store.setPaused(true)
        #expect(try await setup.pass(organizer).isEmpty)
        try setup.store.setPaused(false)
        _ = try await organizer.check(setup.executor)
        try setup.store.turnOff("Downloads") // desligada com um arquivo já na espera
        #expect(try await organizer.check(setup.executor, now: .now.addingTimeInterval(120)).records.isEmpty)
        #expect(setup.has("Downloads/a.pdf"))
    }

    @Test func aRegraContinuaDepoisDeReabrir() throws {
        let setup = try Setup(), since = Date(timeIntervalSince1970: 1_790_000_000)
        try setup.approve("Mesa", [.pdf, .image], since: since); try setup.store.setPaused(true)
        let rules = try ChangeStore(path: setup.home + "/historico.sqlite").rules()
        #expect(rules.list == [AutoRule(place: "Mesa", kinds: [.pdf, .image], since: since)!] && rules.isPaused && rules.active.isEmpty)
    }

    @Test func pastasEAtalhosFicam() async throws {
        let setup = try Setup()
        try setup.approve(); try setup.write("real.pdf")
        try FileManager.default.createDirectory(atPath: setup.home + "/Downloads/projeto.pdf", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: setup.home + "/Downloads/atalho.pdf", withDestinationPath: setup.home + "/real.pdf")
        #expect(try await setup.pass(setup.organizer()).isEmpty)
        #expect(setup.has("Downloads/projeto.pdf") && setup.has("Downloads/atalho.pdf"))
    }

    @Test func avisaQuandoChegaArquivo() async throws {
        let setup = try Setup()
        let (events, feed) = AsyncStream.makeStream(of: Bool.self)
        let watcher = try #require(FolderWatcher(setup.home + "/Downloads") { feed.yield($0) })
        try setup.write("Downloads/a.pdf")
        let gone = await events.first { _ in true }
        #expect(gone == false)
        withExtendedLifetime(watcher) {}
    }

    @Test func grupoSemOQueJaSaiu() {
        let files = ["a", "b"].map { ChangeRequest(source: "/ana/Downloads/\($0).pdf", folder: "/ana/Documents/\($0 == "a" ? "PDFs" : "Recibos")", bytes: 5) }
        let group = OrganizeGroup(id: "x", name: "PDFs", count: 2, bytes: 10, symbol: "", hue: .red, destination: "Documentos",
                                  targets: [.init(folder: "PDFs", count: 1, isNew: true), .init(folder: "Recibos", count: 1, isNew: false)], files: files, isLocked: false, decision: .move)
        let left = group.without(["/ana/Downloads/a.pdf"])
        #expect(left?.count == 1 && left?.bytes == 5 && left?.targets.map(\.folder) == ["Recibos"] && left?.decision == .move)
        #expect(group.without(Set(files.map(\.source))) == nil)
        let tag = Suggestion.tag("Recibos", files.map { ChangeRequest(source: $0.source, tag: "Recibos") }, id: "tag-Recibos", isOn: true)
        #expect(tag.without(["/ana/Downloads/a.pdf"])?.reason == "b.pdf" && tag.without(["/ana/Downloads/a.pdf"])?.isOn == true && tag.without(Set(files.map(\.source))) == nil)
    }
}
