#if DEBUG
import AppKit
import DiskLensCore
import SwiftUI

/// Só em desenvolvimento:
///   `--fotos PASTA` desenha todas as telas em PNG, sem abrir janela na tela
///   `--demonstracao PASTA` desenha as telas do README, com um Mac inventado
///   `--icone ARQUIVO` desenha o ícone do app
///   `--teste-janela` confere se o Dock acompanha a janela
///   `--teste-mudancas` move e manda para a Lixeira de verdade arquivos criados ali mesmo, em uma pasta temporária, e reverte
///   `--teste-conversa [PASTA]` conversa com uma OpenAI de mentira e aprova a proposta
///   `--teste-ponte [PASTA]` fala com o app pela ponte MCP e pela rede, como o Claude e o ai-center fariam, em uma pasta pessoal de mentira
///   `--teste-atualizacao APP DMG VERSÃO` troca um app pelo que está no instalador, com as conferências de verdade
///   `--teste-fluxo [PASTA]` analisa, organiza, aprova e reverte em uma pasta pessoal de mentira, pelos mesmos comandos dos botões
@MainActor
enum DevTools {
    /// Uma OpenAI de mentira: responde na hora e guarda o que recebeu.
    final class FakeNetwork: Network, @unchecked Sendable {
        var pieces: [String] = [], sent: [String] = []
        nonisolated init() {}
        nonisolated func data(_ request: URLRequest) async throws -> (Data, Int) { (Data(#"{"models":[{"slug":"m","display_name":"Modelo de teste","visibility":"list"}]}"#.utf8), 200) }
        nonisolated func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, Error>, Int) {
            sent.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
            let events = pieces.map { piece in "data: " + String(decoding: try! JSONSerialization.data(withJSONObject: ["type": "response.output_text.delta", "delta": piece]), as: UTF8.self) } + [#"data: {"type":"response.completed"}"#]
            return (AsyncThrowingStream { continuation in Task { for event in events { continuation.yield(event); try? await Task.sleep(for: .milliseconds(15)) }; continuation.finish() } }, 200)
        }
    }

    /// no lugar das Chaves do Mac
    final class MemoryStore: SecretStore, @unchecked Sendable {
        private var saved: Data?
        nonisolated init() {}
        nonisolated func load() -> Data? { saved }
        nonisolated func save(_ data: Data) { saved = data }
    }

    static func run(_ model: AppModel) -> Bool {
        let arguments = CommandLine.arguments
        if arguments.contains("--teste-janela") { testWindow(model); return true }
        if arguments.contains("--teste-mudancas") { testChanges(); return true }
        if let index = arguments.firstIndex(of: "--teste-conversa") { testTalk(photos: arguments.count > index + 1 ? URL(fileURLWithPath: arguments[index + 1]) : nil); return true }
        if let index = arguments.firstIndex(of: "--teste-atualizacao"), arguments.count > index + 3, let version = AppVersion(arguments[index + 3]) {
            let app = URL(fileURLWithPath: arguments[index + 1])
            do {
                if let problem = AppUpdate.obstacle(app) { throw problem }
                try AppUpdate.install(URL(fileURLWithPath: arguments[index + 2]), over: app, version: version) { try FileManager.default.removeItem(at: $0) }
                print("trocado")
            } catch { print("recusado: \((error as? AppUpdate.Problem)?.text ?? "\(error)")") }
            exit(0)
        }
        if arguments.contains("--teste-ponte") { testBridge(); return true }
        if let index = arguments.firstIndex(of: "--teste-fluxo") { testFlow(photos: arguments.count > index + 1 ? URL(fileURLWithPath: arguments[index + 1]) : nil); return true }
        if let index = arguments.firstIndex(of: "--icone"), arguments.count > index + 1 { drawIcon(URL(fileURLWithPath: arguments[index + 1])); return true }
        if let index = arguments.firstIndex(of: "--demonstracao"), arguments.count > index + 1 { DemoPhotos.run(URL(fileURLWithPath: arguments[index + 1])); return true }
        guard let index = arguments.firstIndex(of: "--fotos"), arguments.count > index + 1 else { return false }
        let folder = URL(fileURLWithPath: arguments[index + 1])
        Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            await scan(model)
            for dark in [false, true] {
                let suffix = dark ? "-escuro" : ""
                for screen in Screen.allCases {
                    model.screen = screen
                    await save(Shell().environment(model), CGSize(width: 1280, height: 860), dark, folder, "\(screen)\(suffix)")
                }
                model.chat.preview(email: "ana@exemplo.com")
                model.screen = .connections
                await save(Shell().environment(model), CGSize(width: 1280, height: 860), dark, folder, "connected\(suffix)")
                await save(PlanNoticeView(), CGSize(width: 460, height: 330), dark, folder, "plan\(suffix)")
                model.chat.preview(email: nil)
                model.screen = .explore; model.place = "Downloads"; model.isOrganizing = true
                await save(Shell().environment(model), CGSize(width: 1280, height: 860), dark, folder, "organize\(suffix)")
                model.place = "Documentos"; model.isOrganizing = false
                if let report = model.report { await save(ExploreView(report: report, search: "aula").environment(model), CGSize(width: 1056, height: 860), dark, folder, "search\(suffix)", wait: 3) }
                if let item = model.suggestions.first(where: { $0.kind == .move }), let index = model.suggestions.firstIndex(where: { $0.id == item.id }) {
                    model.suggestions[index].isOn = true
                    if let caches = model.suggestions.firstIndex(where: { $0.id == "caches" }) { model.suggestions[caches].isOn = true }
                    model.prepareApproval()
                    while model.preview == nil { try? await Task.sleep(for: .milliseconds(50)) }
                    await save(ApprovalView(preview: model.preview!).environment(model), CGSize(width: 720, height: 620), dark, folder, "approval\(suffix)")
                    model.preview = nil
                }
                for step in 0..<3 { await save(WelcomeView(step: step).environment(model), CGSize(width: 1280, height: 860), dark, folder, "welcome\(step)\(suffix)") }
                await save(MenuBarView { _ in }.environment(model), CGSize(width: 330, height: 372), dark, folder, "menubar\(suffix)")
            }
            exit(0)
        }
        return true
    }

    private static func check(_ name: String, _ passed: Bool) { print(passed ? "ok     " : "FALHOU ", name) }

    private static func testWindow(_ model: AppModel) {
        let controller = MainWindowController(model: model)
        Task {
            check("sem janela, fora do Dock", NSApp.activationPolicy() == .accessory)
            controller.show()
            check("com janela, no Dock", NSApp.activationPolicy() == .regular)
            try? await Task.sleep(for: .milliseconds(300))
            NSApp.windows.first { $0.title == "Disk Lens" }?.performClose(nil)
            try? await Task.sleep(for: .milliseconds(300))
            check("fechou a janela, saiu do Dock e continua rodando", NSApp.activationPolicy() == .accessory && NSApp.isRunning)
            controller.show()
            check("abre de novo", NSApp.windows.contains { $0.title == "Disk Lens" && $0.isVisible })
            exit(0)
        }
    }

    private static func testChanges() {
        let manager = FileManager.default, base = "/private" + NSTemporaryDirectory().replacingOccurrences(of: "/private", with: "") + "disk-lens-\(UUID().uuidString)", home = base + "/casa"
        do {
            for name in ["Documents", "Downloads"] { try manager.createDirectory(atPath: "\(home)/\(name)", withIntermediateDirectories: true) }
            let note = home + "/Downloads/teste disk lens.pdf", installer = home + "/Downloads/teste disk lens.dmg"
            for file in [note, installer] { try Data("teste".utf8).write(to: URL(fileURLWithPath: file)) }
            let executor = ChangeExecutor(safety: SafetyGuard(home: home), store: try ChangeStore(path: base + "/historico.sqlite"))
            let moved = try executor.run(.move, title: "mover", [ChangeRequest(source: note, folder: home + "/Documents/PDFs")])
            check("moveu para a pasta nova", manager.fileExists(atPath: home + "/Documents/PDFs/teste disk lens.pdf") && moved.count(.done) == 1)
            check("reverteu a mudança de lugar", try executor.undo(moved.id).count(.undone) == 1 && manager.fileExists(atPath: note))
            let trashed = try executor.run(.trash, title: "lixeira", [ChangeRequest(source: installer)])
            check("foi para a Lixeira do Mac: \(trashed.items[0].result?.short ?? trashed.items[0].note)", trashed.count(.done) == 1 && !manager.fileExists(atPath: installer))
            let back = try executor.undo(trashed.id)
            check("voltou da Lixeira \(back.items[0].note)", back.count(.undone) == 1 && manager.fileExists(atPath: installer))
        } catch { check("erro: \(error)", false) }
        try? manager.removeItem(atPath: base)
        exit(0)
    }

    /// Tudo o que fica ao lado do caminho até esta pasta: a análise do teste lê só ela.
    private static func allBut(_ folder: String) -> Set<String> {
        var skipped = Set<String>(), current = ""
        for part in folder.split(separator: "/") {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: AppModel.dataVolume + current)) ?? []
            skipped.formUnion(names.filter { $0 != part }.map { current + "/" + $0 })
            current += "/" + part
        }
        return skipped
    }

    /// Espera o scan de verdade, só leitura.
    private static func scan(_ model: AppModel) async {
        model.startScan()
        while model.isScanning { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// O caminho inteiro pelos mesmos comandos dos botões, em uma pasta pessoal de mentira.
    private static func testFlow(photos: URL?) {
        let manager = FileManager.default, base = "/private" + NSTemporaryDirectory().replacingOccurrences(of: "/private", with: "") + "disk-lens-\(UUID().uuidString)", home = base + "/casa"
        func exists(_ path: String) -> Bool { manager.fileExists(atPath: home + "/" + path) }
        let files = ["Downloads/Prova de cálculo.pdf", "Downloads/Nota fiscal.pdf", "Downloads/aula.mp4", "Downloads/musica.mp3", "Downloads/app.dmg", "Documents/GitHub/site/package.json"]
        Task {
            do {
                for folder in ["Documents/GitHub/site", "Downloads", "Movies", "Music", "Pictures", "Desktop"] { try manager.createDirectory(atPath: "\(home)/\(folder)", withIntermediateDirectories: true) }
                for file in files { try Data(repeating: 1, count: 40_000).write(to: URL(fileURLWithPath: home + "/" + file)) }
                let model = AppModel(home: home, storePath: base + "/historico.sqlite", secrets: MemoryStore(), defaults: UserDefaults(suiteName: "disk-lens-dev")!, settle: 1, ignoring: allBut(home), socketPath: "/tmp/disk-lens-fluxo.sock", tokens: MemoryStore(), port: 0)
                await scan(model)
                check("achou os lugares da pasta de teste", Set(model.places.map(\.name)).isSuperset(of: ["Documentos", "Downloads", "Vídeos", "Música"]))
                check("nada vem marcado", model.chosen.isEmpty && !model.suggestions.isEmpty)
                if let installers = model.groups["Downloads"]?.first(where: { $0.name == "Instaladores" }) { model.decide("Downloads", installers.id, .trash) }
                model.reviewOrganize("Downloads")
                check("Organizar leva mover e Lixeira para Revisar", Set(model.chosen.map(\.kind)) == [.move, .trash])
                if let item = model.suggestions.first(where: { $0.id == "tag-Faculdade" }) {
                    if let photos { try manager.createDirectory(at: photos, withIntermediateDirectories: true); await save(TagNamesView(suggestion: item).environment(model), CGSize(width: 520, height: 330), false, photos, "renomear") }
                    model.renameTag(item, to: "Escola Azul", own: [:], always: true)
                }
                check("sugestão renomeada, sem marcar nem criar nada", model.suggestions.contains { $0.title == "Tag Escola Azul" && !$0.isOn } && !model.suggestions.contains { $0.title == "Tag Faculdade" } && FinderTag.read(home + "/Downloads/Prova de cálculo.pdf").isEmpty)
                check("o nome fica guardado e aparece na lista", model.tagPreferences.name(for: "Faculdade") == "Escola Azul" && model.tagNames.contains("Escola Azul") && !model.tagNames.contains("Faculdade"))
                if let index = model.suggestions.firstIndex(where: { $0.id == "tag-Recibos" }) { model.suggestions[index].isOn = true }
                check("sugeriu a tag Recibos para a nota fiscal", model.chosen.first { $0.kind == .tag }?.paths == [home + "/Downloads/Nota fiscal.pdf"])
                // um arquivo muda entre a análise e a aprovação
                try manager.setAttributes([.modificationDate: Date.now.addingTimeInterval(900)], ofItemAtPath: home + "/Downloads/musica.mp3")
                check("instaladores aparecem uma vez só, e só eles contam para a Lixeira", model.suggestions.filter { $0.kind == .trash && !model.isCovered($0) }.count == 1 && model.chosen.filter { $0.kind == .trash }.flatMap(\.paths).count == 1)
                model.prepareApproval()
                while model.preview == nil { try await Task.sleep(for: .milliseconds(30)) }
                let preview = model.preview!
                check("a conferência separa o que mudou", preview.count == 5 && preview.steps.flatMap(\.blocked).map(\.reason) == ["Mudou depois da análise"])
                check("conferir não mexe em nada", files.allSatisfy(exists))
                if let photos {
                    try manager.createDirectory(at: photos, withIntermediateDirectories: true)
                    await save(Shell().environment(model), CGSize(width: 1280, height: 860), false, photos, "fluxo-revisar")
                    await save(ApprovalView(preview: preview).environment(model), CGSize(width: 720, height: 620), false, photos, "fluxo-aprovar")
                }
                model.confirm(preview)
                while model.working != nil || model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
                check("arquivos no lugar novo", exists("Documents/Faculdade/Prova de cálculo.pdf") && exists("Documents/Recibos/Nota fiscal.pdf") && exists("Movies/Aulas/aula.mp4"))
                check("o que mudou ficou onde estava, o instalador saiu", exists("Downloads/musica.mp3") && !exists("Downloads/app.dmg"))
                check("a tag foi junto com o arquivo", FinderTag.read(home + "/Documents/Recibos/Nota fiscal.pdf") == ["Recibos"] && model.tagged.contains { $0.name == "Nota fiscal.pdf" })
                check("três registros no histórico, na tela de Histórico", model.history.count == 3 && model.screen == .history)
                if let photos { await save(Shell().environment(model), CGSize(width: 1280, height: 860), false, photos, "fluxo-historico") }
                for record in model.history {
                    model.undo(record.id)
                    while model.working != nil || model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
                }
                check("reverter tirou a tag", FinderTag.read(home + "/Downloads/Nota fiscal.pdf").isEmpty && model.tagged.allSatisfy { !$0.path.hasPrefix(home) })
                await model.addTag("Aulas", to: home + "/Documents/GitHub")
                check("tag criada em Explorar aparece na hora, sem nova análise", model.report?.places.first { $0.name == "Documentos" }?.folders.first { $0.name == "GitHub" }?.tags == ["Aulas"] && model.tagNames.first == "Aulas")
                await model.addTag("aulas", to: home + "/Documents/GitHub")
                check("tag repetida é recusada com aviso", model.alert != nil && FinderTag.read(home + "/Documents/GitHub") == ["Aulas"])
                model.alert = nil
                let onScreen = model.suggestions.map(\.id)
                try tagLikeFinder(home + "/Documents/GitHub", ["Aulas\n0", "Projeto\n2"])
                await model.refreshFromFinder()
                check("tag criada no Finder aparece sem nova análise", model.tagged.first { $0.name == "GitHub" }?.tags == ["Aulas", "Projeto"] && model.tagNames.contains("Projeto") && model.suggestions.map(\.id) == onScreen)
                try tagLikeFinder(home + "/Documents/GitHub", ["Projeto\n2", "Casa\n0", "Viagem\n0", "Estudo\n0", "Banco\n0", "Saúde\n0", "Fotos\n0", "Aulas\n0"])
                await model.refreshFromFinder()
                check("mais de seis tags, todas na lista", model.tagged.first { $0.name == "GitHub" }?.tags.count == 8)
                if let photos {
                    model.place = "Documentos"
                    for (screen, name) in [(Screen.tags, "tags"), (.explore, "explorar"), (.review, "revisar-tags")] { model.screen = screen; await save(Shell().environment(model), CGSize(width: 1280, height: 860), screen == .explore, photos, "fluxo-\(name)") }
                }
                // a pessoa muda no Finder um arquivo que já recebeu tag
                let bill = home + "/Downloads/Nota fiscal.pdf", moved = home + "/Documents/Escola/Nota fiscal.pdf"
                await model.addTag("Escola Azul", to: bill)
                try manager.createDirectory(atPath: home + "/Documents/Escola", withIntermediateDirectories: true)
                try manager.moveItem(atPath: bill, toPath: moved)
                await model.refreshFromFinder()
                check("arquivo mudado no Finder sai de Revisar e de Organizar", !model.suggestions.flatMap(\.paths).contains(bill) && !(model.groups["Downloads"] ?? []).flatMap(\.files).map(\.source).contains(bill))
                if let item = model.suggestions.first(where: { $0.kind == .tag }) { model.renameTag(item, to: "Outra", own: [:], always: false) }
                check("renomear outra sugestão não traz de volta", !model.suggestions.flatMap(\.paths).contains(bill))
                if let record = model.history.first { model.undo(record.id) }
                while model.working != nil || model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
                check("reverter acha o arquivo na pasta nova e tira só a tag", FinderTag.read(moved).isEmpty && manager.fileExists(atPath: moved))
                try manager.moveItem(atPath: moved, toPath: bill)
                try manager.removeItem(atPath: home + "/Documents/Escola")
                check("reverter devolveu tudo e tirou as pastas criadas", files.allSatisfy(exists) && !exists("Documents/Faculdade") && !exists("Movies/Aulas"))
                if let photos { await save(Shell().environment(model), CGSize(width: 1280, height: 860), true, photos, "fluxo-revertido") }
                try await testOld(model, home)
                try await testDeep(model, home, photos)
                try await testSearch(model, home, photos)
                try await testChoices(model, home, photos)
                try await testRule(model, home, photos)
            } catch { check("erro: \(error)", false) }
            try? manager.removeItem(atPath: base)
            UserDefaults(suiteName: "disk-lens-dev")?.removePersistentDomain(forName: "disk-lens-dev")
            exit(0)
        }
    }

    /// Um arquivo velho em Downloads que acabou de chegar não pode ser sugerido como antigo.
    private static func testOld(_ model: AppModel, _ home: String) async throws {
        while model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
        let file = home + "/Downloads/baixado agora.pdf"
        try Data(repeating: 1, count: 40_000).write(to: URL(fileURLWithPath: file))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_500_000_000)], ofItemAtPath: file)
        await scan(model)
        check("arquivo com data antiga que acabou de chegar não é \"sem uso\"", !model.suggestions.filter(\.isPersonal).flatMap(\.paths).contains(file) && model.groups["Downloads"]?.flatMap(\.files).contains { $0.source == file } == true)
        try FileManager.default.removeItem(atPath: file)
        await scan(model)
    }

    /// Acha uma cópia, respeita as pastas escolhidas e nunca deixa saírem as duas.
    private static func testDeep(_ model: AppModel, _ home: String, _ photos: URL?) async throws {
        let manager = FileManager.default, keep = home + "/Documents/Escola/lista.pdf", copy = home + "/Downloads/lista (1).pdf", secret = home + "/Movies/lista.pdf", note = home + "/Documents/Escola/anotacoes.txt"
        try manager.createDirectory(atPath: home + "/Documents/Escola", withIntermediateDirectories: true)
        for path in [keep, copy, secret] { try Data(repeating: 9, count: 60_000).write(to: URL(fileURLWithPath: path)) }
        try Data("O professor da disciplina marcou a prova.".utf8).write(to: URL(fileURLWithPath: note))
        await scan(model)
        if let photos, let report = model.report {
            var options = DeepAnalyzer.Options(); options.folders = [home + "/Documents/Escola"]
            for dark in [false, true] { await save(DeepView(report: report, options: options).environment(model), CGSize(width: 600, height: 660), dark, photos, "profunda\(dark ? "-escuro" : "")") }
        }
        var options = DeepAnalyzer.Options()
        options.folders = [home + "/Documents/Escola"]; options.loose = [home + "/Downloads"]; options.readsText = true
        model.startDeep(options)
        while model.deepProgress != nil { try await Task.sleep(for: .milliseconds(30)) }
        try await Task.sleep(for: .milliseconds(100))
        let item = model.suggestions.first { $0.id == "extra-copias" }
        check("achou a cópia só nas pastas escolhidas, sem marcar", item?.changes.first { $0.source == copy }?.twin?.path == keep && item?.paths.contains(secret) == false && item?.isOn == false)
        check("sugeriu a tag pelo texto, com o nome que a pessoa prefere", model.suggestions.contains { $0.id.hasPrefix("extra-conteudo-") && $0.paths == [note] && $0.changes[0].tag == model.tagPreferences.name(for: "Faculdade") })
        await scan(model)
        check("nova análise não perde o que a profunda achou", model.suggestions.contains { $0.id == "extra-copias" })
        for index in model.suggestions.indices { model.suggestions[index].pickOnly(model.suggestions[index].id == "extra-copias" ? [copy] : []) }
        if let photos {
            model.screen = .analysis
            await save(Shell().environment(model), CGSize(width: 1280, height: 1100), false, photos, "profunda-resultado")
            await save(ReviewView(opened: "extra-copias").environment(model), CGSize(width: 1056, height: 860), false, photos, "profunda-revisar")
        }
        // a pessoa marca também a que ficaria
        model.suggestions.append(Suggestion(id: "teste-dupla", kind: .trash, title: "A outra", reason: "", changes: [ChangeRequest(source: keep)], isOn: true))
        model.prepareApproval()
        while model.preview == nil { try await Task.sleep(for: .milliseconds(30)) }
        check("com as duas marcadas, uma sempre fica", model.preview?.steps.flatMap(\.allowed).map(\.source) == [keep] && model.preview?.steps.flatMap(\.blocked).map(\.path) == [copy])
        model.preview = nil
        for path in [copy, secret] { try manager.removeItem(atPath: path) }
        try manager.removeItem(atPath: home + "/Documents/Escola")
        await scan(model)
        try await Task.sleep(for: .milliseconds(200))
        check("o que sumiu do disco sai de Revisar", !model.suggestions.flatMap(\.paths).contains { [copy, note].contains($0) })
        for item in model.suggestions where item.isExtra { model.dismiss(item.id) }
    }

    private static func testSearch(_ model: AppModel, _ home: String, _ photos: URL?) async throws {
        while model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
        guard let report = model.report else { return check("análise pronta para a busca", false) }
        check("a busca acha arquivo sem acento e pasta de dentro", FileSearch.find("calculo", report).map(\.name) == ["Prova de cálculo.pdf"] && FileSearch.find("SITE", report).first?.path == home + "/Documents/GitHub/site")
        check("texto estranho não vira comando na busca", FileSearch.find("\" || kMDItemFSName == \"*", report).isEmpty && FileSearch.expression("a\"*") == "kMDItemFSName == \"*a\\\"\\**\"cd")
        check("abrir um resultado leva até a pasta", report.trail(to: home + "/Documents/GitHub/site").map { $0.place == "Documentos" && $0.folders.map(\.name) == ["GitHub", "site"] } == true)
    }

    /// Desmarca um arquivo, manda outro para uma pasta escolhida e aprova só o que ficou marcado.
    private static func testChoices(_ model: AppModel, _ home: String, _ photos: URL?) async throws {
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home + "/" + path) }
        while model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
        await scan(model)
        for item in model.suggestions.indices { model.suggestions[item].isOn = false }
        model.reviewOrganize("Downloads")
        let id = "organizar-Downloads", bill = home + "/Downloads/Nota fiscal.pdf"
        guard let index = model.suggestions.firstIndex(where: { $0.id == id }) else { return check("sugestão de Downloads", false) }
        model.suggestions[index].pick(home + "/Downloads/aula.mp4", false)
        if let school = Destination(place: "Documentos", folder: "Escola") { model.send(id, [bill], to: school) }
        check("destino trocado só na sugestão", model.suggestions.first { $0.id == id }?.changes.first { $0.source == bill }?.folder == home + "/Documents/Escola" && !exists("Documents/Escola") && exists("Downloads/Nota fiscal.pdf"))
        if let photos, let item = model.suggestions.first(where: { $0.id == id }), let change = item.changes.first(where: { $0.source == bill }) {
            model.screen = .review
            for dark in [false, true] { await save(ReviewView(opened: id).environment(model), CGSize(width: 1056, height: 860), dark, photos, "escolher\(dark ? "-escuro" : "")") }
            await save(DestinationPicker(item: item, change: change, start: model.destination(change)) {}.environment(model), CGSize(width: 290, height: 380), false, photos, "destino")
        }
        await model.refreshFromFinder()
        model.prepareApproval()
        while model.preview == nil { try await Task.sleep(for: .milliseconds(30)) }
        check("a conferência leva só os marcados", model.preview!.count == 3 && !model.preview!.steps.flatMap(\.allowed).contains { $0.source.hasSuffix("aula.mp4") })
        model.confirm(model.preview!)
        while model.working != nil || model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
        check("cada um foi para o destino escolhido, e o desmarcado ficou", exists("Documents/Escola/Nota fiscal.pdf") && exists("Documents/Faculdade/Prova de cálculo.pdf") && exists("Downloads/aula.mp4"))
        if let record = model.history.first { model.undo(record.id) }
        while model.working != nil || model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
        check("reverter desfaz também a pasta escolhida", exists("Downloads/Nota fiscal.pdf") && !exists("Documents/Escola"))
    }

    /// Aprova uma regra, deixa um arquivo chegar, reverte, pausa e desliga.
    private static func testRule(_ model: AppModel, _ home: String, _ photos: URL?) async throws {
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home + "/" + path) }
        func arrive(_ name: String) throws { try Data(repeating: 2, count: 5_000).write(to: URL(fileURLWithPath: home + "/Downloads/" + name)) }
        func wait(_ seconds: Double, until done: () -> Bool) async { let end = Date.now.addingTimeInterval(seconds); while !done(), .now < end { try? await Task.sleep(for: .milliseconds(50)) } }
        while model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
        var notices: [RuleNotice] = []
        model.notify = { notices.append($0) }
        model.startRules()
        try arrive("antes.pdf")
        await wait(2.5) { exists("Documents/PDFs/antes.pdf") }
        check("sem regra aprovada, nada se mexe", model.rules.list.isEmpty && exists("Downloads/antes.pdf"))
        if let videos = model.groups["Downloads"]?.first(where: { $0.name == "Vídeos" }) { model.decide("Downloads", videos.id, .keep) }
        model.askRule("Downloads")
        check("pedir a regra só abre a aprovação, sem o que a pessoa quis deixar", model.rules.list.isEmpty && model.ruleDraft.map { !$0.kinds.contains(.video) && $0.kinds.contains(.pdf) } == true)
        if let photos, let draft = model.ruleDraft { for dark in [false, true] { await save(RuleView(place: draft.place, kinds: draft.kinds).environment(model), CGSize(width: 560, height: 640), dark, photos, "regra\(dark ? "-escuro" : "")") } }
        model.approveRule("Downloads", model.ruleDraft?.kinds ?? [])
        try await Task.sleep(for: .milliseconds(1100)) // a data de chegada pode vir em segundos inteiros
        let marked = model.suggestions.map(\.id)
        try arrive("chegou agora.pdf"); try arrive("filme.mp4"); try arrive("novo.dmg"); try arrive("editando.xlsx"); try arrive("~$editando.xlsx")
        await wait(15) { exists("Documents/PDFs/chegou agora.pdf") && model.history.first?.author == .rule }
        check("arquivo novo foi para a pasta certa", exists("Documents/PDFs/chegou agora.pdf") && !exists("Downloads/chegou agora.pdf"))
        check("o que já estava, os outros tipos e instaladores ficaram", ["antes.pdf", "Prova de cálculo.pdf", "filme.mp4", "novo.dmg", "app.dmg"].allSatisfy { exists("Downloads/" + $0) })
        check("avisou uma vez, com o arquivo no lugar novo", notices.map(\.title) == ["chegou agora.pdf foi movido"] && notices.first?.body == "De Downloads para Documentos › PDFs." && notices.first?.paths == [home + "/Documents/PDFs/chegou agora.pdf"])
        check("planilha aberta no Excel não sai do lugar", exists("Downloads/editando.xlsx") && model.filesInUse == [home + "/Downloads/editando.xlsx"])
        check("o histórico diz que foi a regra, e as sugestões continuam", model.history.first?.title == "Arrumar Downloads sozinho" && model.movedToday("Downloads") == 1 && model.suggestions.map(\.id) == marked)
        if let photos {
            model.screen = .explore; model.place = "Downloads"; model.isOrganizing = true
            await save(Shell().environment(model), CGSize(width: 1280, height: 860), false, photos, "regra-ligada")
            model.screen = .history
            await save(Shell().environment(model), CGSize(width: 1280, height: 860), false, photos, "regra-historico")
            for dark in [false, true] { await save(MenuBarView { _ in }.environment(model), CGSize(width: 330, height: 400), dark, photos, "regra-menu\(dark ? "-escuro" : "")") }
        }
        if let record = model.history.first { model.undo(record.id) }
        while model.working != nil || model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
        await wait(3) { !exists("Downloads/chegou agora.pdf") }
        check("o que foi revertido fica em Downloads", exists("Downloads/chegou agora.pdf"))
        model.pauseRules(true)
        try arrive("na pausa.pdf")
        await wait(2.5) { !exists("Downloads/na pausa.pdf") }
        check("pausada, a regra não move", exists("Downloads/na pausa.pdf"))
        if let photos { await save(MenuBarView { _ in }.environment(model), CGSize(width: 330, height: 400), false, photos, "regra-pausada") }
        model.pauseRules(false)
        await wait(15) { exists("Documents/PDFs/na pausa.pdf") } // se outro programa estiver lendo o arquivo, a regra tenta de novo depois
        check("ao retomar, arruma o que chegou na pausa", exists("Documents/PDFs/na pausa.pdf"))
        model.turnOffRule("Downloads")
        try arrive("depois.pdf")
        await wait(2.5) { !exists("Downloads/depois.pdf") }
        check("desligada, a regra não move", exists("Downloads/depois.pdf") && model.rules.list.isEmpty)
    }

    /// Pergunta, recebe uma proposta, leva para Revisar e aprova, em uma pasta pessoal de mentira.
    private static func testTalk(photos: URL?) {
        let manager = FileManager.default, base = "/private" + NSTemporaryDirectory().replacingOccurrences(of: "/private", with: "") + "disk-lens-\(UUID().uuidString)", home = base + "/casa"
        Task {
            do {
                for folder in ["Documents", "Downloads", "Movies"] { try manager.createDirectory(atPath: "\(home)/\(folder)", withIntermediateDirectories: true) }
                try Data(repeating: 1, count: 90_000).write(to: URL(fileURLWithPath: home + "/Downloads/fatura de luz.pdf"))
                try Data(repeating: 1, count: 40_000).write(to: URL(fileURLWithPath: home + "/Downloads/app.dmg"))
                let secrets = MemoryStore(), network = FakeNetwork()
                secrets.save(Data(#"{"hostID":"h","clientID":"c","email":"ana@exemplo.com","accessToken":"a","refreshToken":"r","expires":4000000000,"scopes":["chatgpt.tokens.use.direct"]}"#.utf8))
                let model = AppModel(home: home, storePath: base + "/historico.sqlite", secrets: secrets, network: network, defaults: UserDefaults(suiteName: "disk-lens-dev-conversa")!, ignoring: allBut(home), socketPath: "/tmp/disk-lens-conversa.sock", tokens: MemoryStore(), port: 0)
                await model.chat.load()
                check("a conta de teste está conectada", model.chat.status.canUsePlan && model.chat.model?.name == "Modelo de teste")
                await scan(model)
                network.pieces = ["Achei dois arquivos soltos:\n\n- **fatura de luz**, 90 KB\n- um instalador, 40 KB", "\n\nQuer guardar a fatura?\n", "```disk", "lens\n[{\"tipo\":\"mover\",\"titulo\":\"Guardar a fatura\",\"motivo\":\"É uma conta de casa\",",
                                  "\"itens\":[\"a1\",\"a77\"],\"lugar\":\"Documentos\",\"pasta\":\"Contas de casa\"}]\n```"]
                model.ask("Arrume meus Downloads")
                while model.conversation.isAnswering { try await Task.sleep(for: .milliseconds(20)) }
                let line = model.conversation.lines.last!
                check("resposta sem o bloco, com uma proposta", line.text.hasPrefix("Achei dois") && line.text.hasSuffix("Quer guardar a fatura?") && line.proposals.count == 1 && line.proposals[0].changes.count == 1)
                check("o pedido não leva caminhos", network.sent.count == 1 && !network.sent[0].contains("/casa") && !network.sent[0].contains(base) && network.sent[0].contains("fatura de luz.pdf"))
                check("nada mudou só por conversar", manager.fileExists(atPath: home + "/Downloads/fatura de luz.pdf") && model.chosen.isEmpty)
                if let photos {
                    try manager.createDirectory(at: photos, withIntermediateDirectories: true)
                    model.screen = .chat
                    for dark in [false, true] { await save(Shell().environment(model), CGSize(width: 1280, height: 860), dark, photos, "conversa\(dark ? "-escuro" : "")") }
                    await save(BriefingView(text: model.briefing!.text), CGSize(width: 680, height: 600), false, photos, "enviado")
                }
                model.take(line.proposals[0])
                check("a proposta chega marcada em Revisar", model.screen == .review && model.chosen.map(\.title) == ["Guardar a fatura"])
                model.prepareApproval()
                while model.preview == nil { try await Task.sleep(for: .milliseconds(30)) }
                model.confirm(model.preview!)
                while model.working != nil || model.isScanning { try await Task.sleep(for: .milliseconds(50)) }
                check("aprovada, a fatura foi para a pasta nova", manager.fileExists(atPath: home + "/Documents/Contas de casa/fatura de luz.pdf"))
                check("o histórico diz que veio da IA", model.history.first?.author == .assistant)
                // sugestões automáticas: só com a chave ligada, e nunca marcadas
                try Data(repeating: 1, count: 50_000).write(to: URL(fileURLWithPath: home + "/Downloads/boleto do aluguel.pdf"))
                try Data(repeating: 1, count: 50_000).write(to: URL(fileURLWithPath: home + "/Movies/segredo.mp4"))
                await scan(model)
                try await Task.sleep(for: .milliseconds(200))
                check("desligada, a análise não chama a IA", network.sent.count == 1 && model.aloneStatus.isEmpty)
                network.pieces = ["```disklens\n[{\"tipo\":\"mover\",\"titulo\":\"Guardar o aluguel\",\"motivo\":\"Conta de casa\",\"itens\":[\"a1\"],\"lugar\":\"Documentos\",\"pasta\":\"Casa\"},{\"tipo\":\"lixeira\",\"titulo\":\"Repetida\",\"motivo\":\"\",\"itens\":[\"s1\"]}]\n```"]
                model.hiddenPlaces = ["Vídeos"]
                model.suggestsAlone = true
                while model.aloneStatus.isEmpty || model.aloneStatus.hasPrefix("Pedindo") { try await Task.sleep(for: .milliseconds(30)) }
                let ideas = model.suggestions.filter { $0.id.hasPrefix("ia-auto-") }
                check("ligada, traz só o que é novo, sem marcar", network.sent.count == 2 && ideas.map(\.title) == ["Guardar o aluguel"] && model.chosen.isEmpty)
                check("lugar escondido não vai para a IA", network.sent[1].contains("boleto do aluguel") && !network.sent[1].contains("segredo"))
                await scan(model)
                try await Task.sleep(for: .milliseconds(200))
                check("nova análise no mesmo dia não chama a IA de novo, e a proposta continua", network.sent.count == 2 && model.suggestions.contains { $0.title == "Guardar o aluguel" })
                if let photos { model.screen = .connections; for dark in [false, true] { await save(Shell().environment(model), CGSize(width: 1280, height: 860), dark, photos, "conexoes\(dark ? "-escuro" : "")") } }
                if let id = ideas.first?.id { model.dismiss(id) }
                check("dispensada, a proposta sai", !model.suggestions.contains { $0.title == "Guardar o aluguel" })
                model.suggestsAlone = false; model.hiddenPlaces = []
                model.sharesNames = false; model.sharesSizes = false
                model.ask("De novo")
                check("com tudo desligado, nada é enviado", network.sent.count == 2 && model.briefing == nil)
                model.sharesNames = true; model.sharesSizes = true
            } catch { check("erro: \(error)", false) }
            UserDefaults(suiteName: "disk-lens-dev-conversa")?.removePersistentDomain(forName: "disk-lens-dev-conversa")
            try? manager.removeItem(atPath: base)
            exit(0)
        }
    }

    /// A ponte de verdade, em outro processo, falando com este app.
    private static func testBridge() {
        let manager = FileManager.default, base = "/private" + NSTemporaryDirectory().replacingOccurrences(of: "/private", with: "") + "disk-lens-\(UUID().uuidString)", home = base + "/casa"
        let socket = "/tmp/disk-lens-\(ProcessInfo.processInfo.processIdentifier).sock", suite = "disk-lens-dev-ponte-\(ProcessInfo.processInfo.processIdentifier)"
        func talk(_ lines: [String]) async throws -> [[String: Any]] {
            let process = Process(), input = Pipe(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("disk-lens-mcp")
            process.environment = ["DISK_LENS_SOCKET": socket]
            process.standardInput = input; process.standardOutput = output
            try process.run()
            input.fileHandleForWriting.write(Data((lines.joined(separator: "\n") + "\n").utf8))
            try input.fileHandleForWriting.close()
            let data = await Task.detached { output.fileHandleForReading.readDataToEndOfFile() }.value
            return data.split(separator: 10).compactMap { try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] }
        }
        func text(_ answer: [String: Any]?) -> String { (((answer?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "" }
        let hello = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"teste","version":"1"}}}"#
        let summary = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"resumo_do_disco","arguments":{}}}"#
        Task {
            do {
                for folder in ["Documents", "Downloads", "Movies"] { try manager.createDirectory(atPath: "\(home)/\(folder)", withIntermediateDirectories: true) }
                try Data(repeating: 1, count: 90_000).write(to: URL(fileURLWithPath: home + "/Downloads/fatura de luz.pdf"))
                let model = AppModel(home: home, storePath: base + "/historico.sqlite", secrets: MemoryStore(), defaults: UserDefaults(suiteName: suite)!, ignoring: allBut(home), socketPath: socket, tokens: MemoryStore(), port: 0)
                model.bridge.start(model)
                var answers = try await talk([hello, summary])
                check("desligada, a ponte responde, mas não mostra nada do disco", answers.count == 2 && text(answers.last).contains("não respondeu") && !manager.fileExists(atPath: socket))
                model.bridge.setClaude(true)
                answers = try await talk([hello, #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, #"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#, summary, #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"buscar_no_disco","arguments":{"texto":"fatura"}}}"#])
                let info = text(answers.count == 4 ? answers[2] : nil)
                check("ligada, lista as ferramentas e entrega o resumo, sem caminhos", answers.count == 4 && info.contains("fatura de luz.pdf") && !info.contains(base) && !info.contains("/casa"))
                check("a busca diz onde está, sem o caminho completo", text(answers.last).contains("\"onde\":\"Downloads\"") && !text(answers.last).contains(base))
                let id = info.split(separator: "\n").first.map { String($0.dropFirst("Código do resumo: ".count)) } ?? ""
                func propose(_ id: String) -> String { #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"propor_mudancas","arguments":{"resumo":"\#(id)","propostas":[{"tipo":"mover","titulo":"Guardar a fatura","motivo":"Conta de casa","itens":["a1"],"lugar":"Documentos","pasta":"Casa"}]},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"# }
                answers = try await talk([propose("rfalso")])
                check("proposta com resumo desconhecido é recusada", text(answers.last).contains("não vale mais") && !model.suggestions.contains(where: \.isExtra))
                answers = try await talk([propose(id)])
                let item = model.suggestions.first(where: \.isExtra)
                check("a proposta chega em Revisar, desmarcada, e nada muda no disco", item?.title == "Guardar a fatura" && item?.isOn == false && item?.reason.hasPrefix("Proposta do Claude") == true && manager.fileExists(atPath: home + "/Downloads/fatura de luz.pdf"))
                answers = try await talk([propose(id), #"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"aprovar","arguments":{}}}"#])
                check("repetida não entra de novo, e não existe ferramenta de aprovar", model.suggestions.filter(\.isExtra).count == 1 && (answers.last?["error"] as? [String: Any])?["code"] as? Int == -32602)
                model.sharesNames = false; model.sharesSizes = false
                answers = try await talk([summary])
                check("com tudo desligado em \"O que a IA vê\", nada sai", text(answers.last).contains("não liberou") && !text(answers.last).contains("fatura"))
                model.sharesNames = true; model.sharesSizes = true
                // pela rede: mesmo pedido, com endereço e token
                @MainActor func post(_ token: String?, _ body: String = summary) async -> (status: Int?, text: String) {
                    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(model.bridge.port)/mcp")!, timeoutInterval: 5)
                    request.httpMethod = "POST"; request.httpBody = Data(body.utf8); request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
                    guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request) else { return (nil, "") }
                    return ((response as? HTTPURLResponse)?.statusCode, text((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]))
                }
                check("a rede começa fechada e sem token", !model.bridge.isNetworkOn && model.bridge.token == nil)
                model.bridge.openNetwork(PeerAddress("127.0.0.1")!)
                while model.bridge.port == 0, model.bridge.networkProblem == nil { try await Task.sleep(for: .milliseconds(20)) }
                let token = model.bridge.token ?? "", remote = await post(token)
                check("pela rede, com o token, o resumo chega", remote.status == 200 && remote.text.contains("fatura de luz.pdf") && !remote.text.contains(base))
                let without = await post(nil)
                check("sem o token, nada sai", without.status == 401 && without.text.isEmpty)
                let code = remote.text.split(separator: "\n").first.map { String($0.dropFirst("Código do resumo: ".count)) } ?? ""
                _ = await post(token, #"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"propor_mudancas","arguments":{"resumo":"\#(code)","propostas":[{"tipo":"tag","titulo":"Marcar contas","itens":["a1"],"tag":"Casa"}]}}}"#)
                check("a proposta da rede chega identificada e desmarcada", model.suggestions.contains { $0.title == "Marcar contas" && !$0.isOn && $0.reason.hasPrefix("Proposta recebida pela rede") })
                model.bridge.renewToken()
                try await Task.sleep(for: .milliseconds(400))
                let old = await post(token), new = await post(model.bridge.token)
                check("trocar o token derruba o antigo", old.status == 401 && new.status == 200)
                if let photos = CommandLine.arguments.last, photos.hasPrefix("/"), photos != CommandLine.arguments[0] {
                    let folder = URL(fileURLWithPath: photos)
                    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                    model.screen = .connections
                    for dark in [false, true] { await save(Shell().environment(model), CGSize(width: 1280, height: 860), dark, folder, "conexoes\(dark ? "-escuro" : "")") }
                    let sample = ###"[{"tag_name":"v9.0.0","draft":false,"body":"## Novidades\n\n- Funciona em Macs com **Intel**.\n- Avisa quando há versão nova.\n\n## Correções\n\n- A lista de [tags](https://exemplo.com) abre mais rápido.","html_url":"https://github.com/Gril0/disk-lens/releases/tag/v9.0.0","assets":[{"name":"a.dmg","size":9,"browser_download_url":"https://github.com/Gril0/disk-lens/releases/download/v9.0.0/a.dmg"}]}]"###
                    model.updates.preview(try AppRelease.newest(in: Data(sample.utf8), above: AppVersion("0.2.1-beta")!))
                    for dark in [false, true] { await save(UpdateView().environment(model), CGSize(width: 520, height: 520), dark, folder, "atualizar\(dark ? "-escuro" : "")") }
                    model.screen = .overview
                    await save(MenuBarView { _ in }.environment(model), CGSize(width: 330, height: 430), false, folder, "atualizar-menu")
                    model.updates.preview(nil)
                    await save(NetworkSetupView(address: "192.168.0.20").environment(model), CGSize(width: 540, height: 520), false, folder, "rede")
                    for dark in [false, true] { await save(ClaudeSetupView().environment(model), CGSize(width: 560, height: 600), dark, folder, "claude\(dark ? "-escuro" : "")") }
                }
                model.bridge.closeNetwork()
                let closed = await post(model.bridge.token)
                check("desligar fecha a rede na hora", closed.status == nil && !model.bridge.isNetworkOn)
                model.bridge.setClaude(false)
                check("desligar fecha a ponte na hora", !manager.fileExists(atPath: socket))
            } catch { check("erro: \(error)", false) }
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? manager.removeItem(atPath: base)
            exit(0)
        }
    }

    private static func drawIcon(_ file: URL) {
        let icon = ZStack {
            RoundedRectangle(cornerRadius: 186, style: .continuous).fill(LinearGradient(colors: [Color(0xFFFFFF, 0xFFFFFF), Color(0xE4E9FA, 0xE4E9FA)], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824).shadow(color: .black.opacity(0.25), radius: 16, y: 10)
            Rings(used: 0.64, cleanup: 0.145, organized: 0.38, size: 610, line: 62)
        }
        .frame(width: 1024, height: 1024)
        let renderer = ImageRenderer(content: icon)
        if let image = renderer.cgImage { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file) }
        exit(0)
    }

    /// Grava as tags como o Finder faz, por fora do app.
    private static func tagLikeFinder(_ path: String, _ tags: [String]) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
        guard data.withUnsafeBytes({ setxattr(path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, data.count, 0, 0) }) == 0 else { throw POSIXError(.EIO) }
    }

    private static func save(_ view: some View, _ size: CGSize, _ dark: Bool, _ folder: URL, _ name: String, wait: Double = 0.12) async {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.foregroundStyle(Theme.text).background(Theme.background))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .seconds(wait))
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        window.close()
    }
}
#endif
