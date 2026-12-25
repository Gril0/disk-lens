import Foundation
import Testing
@testable import DiskLensCore

private func report(_ folder: URL, now: Date = .now, tags: [String: [String]] = [:]) -> DiskReport {
    let scan = DiskScanner(root: folder.path, looseFolders: DiskReport.looseFolders(home: "/ana")).run()
    return DiskReport(scan: scan, estimate: .init(totalBytes: 100_000_000, freeBytes: 50_000_000, items: 10), home: "/ana", tags: tags, now: now)
}

@Suite struct Relatorio {
    @Test func achaSobrasDeProjetoSemConfundirComPastaDaPessoa() throws {
        try withTree { folder in
            try write(folder, "ana/Documents/GitHub/site/.git/HEAD"); try write(folder, "ana/Documents/GitHub/site/node_modules/x/a.js", 2_000_000)
            try write(folder, "ana/Documents/GitHub/app/.git/HEAD"); try write(folder, "ana/Documents/GitHub/app/Sources/a.swift"); try write(folder, "ana/Documents/GitHub/app/.build/b", 2_000_000)
            try write(folder, "ana/Documents/target/meu trabalho.docx", 2_000_000) // "target" sem "src" ao lado é da pessoa
            let result = report(folder)
            let item = try #require(result.suggestions.first { $0.id == "sobras-em-uso" })
            #expect(Set(item.paths) == ["/ana/Documents/GitHub/site/node_modules", "/ana/Documents/GitHub/app/.build"])
            #expect(result.suggestions.allSatisfy { !$0.isOn }) // nada vem marcado
            #expect(result.profiles.map(\.name) == ["Programador"])
            let later = report(folder, now: .now.addingTimeInterval(200 * 86400))
            #expect(later.suggestions.contains { $0.id == "sobras-paradas" })
        }
    }

    @Test func pastaDeAppFicaTravada() throws {
        try withTree { folder in
            try write(folder, "ana/Documents/GitHub/x/a"); try write(folder, "ana/Documents/Viagem/b")
            let result = report(folder, tags: ["/ana/Documents/Viagem": ["Pessoal"]])
            let folders = try #require(result.places.first { $0.name == "Documentos" }?.folders)
            #expect(folders.first { $0.name == "GitHub" }?.movable == false)
            #expect(folders.first { $0.name == "Viagem" }?.movable == true)
            #expect(folders.first { $0.name == "Viagem" }?.tags == ["Pessoal"])
            #expect(result.taggedFolders == 1 && result.totalFolders == 2)
            #expect(result.groups["Documentos"]?.first { $0.name == "GitHub" }?.isLocked == true)
        }
    }

    @Test func separaArquivosSoltosPorAssunto() throws {
        try withTree { folder in
            for name in ["Prova de cálculo.pdf", "Nota Fiscal 12.pdf", "manual.pdf", "musica.mp3", "2026-12-24 15-41-35.mov", "app.dmg", "baixando.crdownload", "segredo.enc"] {
                try write(folder, "ana/Downloads/\(name)")
            }
            try write(folder, "ana/Documents/Faculdade/x"); try write(folder, "ana/Movies/a/y"); try write(folder, "ana/Music/a/z")
            let result = report(folder), groups = try #require(result.groups["Downloads"])
            let pdfs = try #require(groups.first { $0.name == "PDFs" })
            #expect(Dictionary(uniqueKeysWithValues: pdfs.targets.map { ($0.folder, $0.isNew) }) == ["Faculdade": false, "Recibos": true, "PDFs": true])
            #expect(groups.first { $0.name == "Vídeos" }?.targets.map(\.folder) == ["Gravações de tela"])
            #expect(groups.first { $0.name == "Áudios" }?.destination == "Música")
            #expect(groups.first { $0.name == "Instaladores" }?.decision == .keep) // nada vai para a Lixeira sem a pessoa escolher
            #expect(groups.reduce(0) { $0 + $1.count } == 7) // o download em andamento fica de fora
            #expect(result.doubts.map(\.name) == ["segredo.enc"])
        }
    }

    @Test func somaAppComOsDadosDele() throws {
        try withTree { folder in
            try write(folder, "Applications/Steam.app/bin", 50_000); try write(folder, "ana/Library/Application Support/Steam/jogo", 900_000)
            try write(folder, "ana/Library/Containers/com.exemplo.notas/dados", 20_000)
            let apps = try #require(report(folder).places.first { $0.name == "Apps" })
            #expect(apps.folders.map(\.name) == ["Steam", "Notas"])
            #expect(apps.folders[0].bytes > 900_000 && apps.folders[0].files == 2)
        }
    }
}

@Suite struct SugestoesDeTag {
    @Test func porAssuntoSemRepetirAsQueJaTem() throws {
        try withTree { folder in
            try write(folder, "ana/Documents/GitHub/site/.git/HEAD"); try write(folder, "ana/Documents/Faculdade/a"); try write(folder, "ana/Documents/Relatório do cliente/a"); try write(folder, "ana/Documents/Coisas/a")
            try write(folder, "ana/Downloads/Nota fiscal.pdf"); try write(folder, "ana/Downloads/foto.png")
            let result = report(folder, tags: ["/ana/Documents/Faculdade": ["faculdade"]])
            let found = Dictionary(uniqueKeysWithValues: result.suggestions.filter { $0.kind == .tag }.map { ($0.title, $0.changes.map(\.source)) })
            #expect(found == ["Tag Código": ["/ana/Documents/GitHub"], "Tag Trabalho": ["/ana/Documents/Relatório do cliente"], "Tag Recibos": ["/ana/Downloads/Nota fiscal.pdf"]])
        }
    }

    @Test func aprendeONomePreferido() throws {
        try withTree { folder in
            try write(folder, "ana/Documents/Relatório do cliente/a"); try write(folder, "ana/Documents/Contratos/a")
            for name in ["Pagamento Escola Azul.xlsx", "Recibo do mercado.pdf", "Escola Azul - turma 2.png", "Azulejo.png"] { try write(folder, "ana/Downloads/\(name)") }
            let result = report(folder)
            func found(_ preferences: TagPreferences) -> [String: Set<String>] {
                Dictionary(uniqueKeysWithValues: result.tagSuggestions(preferences).map { ($0.changes[0].tag!, Set($0.paths.map { ($0 as NSString).lastPathComponent })) })
            }
            var preferences = TagPreferences()
            #expect(found(preferences) == ["Trabalho": ["Relatório do cliente", "Contratos"], "Recibos": ["Pagamento Escola Azul.xlsx", "Recibo do mercado.pdf"]])
            preferences.rename(["/ana/Documents/Contratos", "/ana/Documents/Relatório do cliente"], to: "Acme", topic: "Trabalho", always: true)
            preferences.rename(["/ana/Downloads/Pagamento Escola Azul.xlsx"], to: "Escola Azul", topic: "Recibos", always: false)
            #expect(found(preferences) == ["Acme": ["Relatório do cliente", "Contratos"], "Escola Azul": ["Pagamento Escola Azul.xlsx", "Escola Azul - turma 2.png"], "Recibos": ["Recibo do mercado.pdf"]])
            let saved = try JSONDecoder().decode(TagPreferences.self, from: JSONEncoder().encode(preferences))
            #expect(saved == preferences)
            preferences.rename([], to: "Trabalho", topic: "Trabalho", always: true) // volta ao genérico
            #expect(preferences.topics.isEmpty)
        }
    }

    @Test func renomearSeparaPorNome() {
        let item = Suggestion.tag("Recibos", ["a", "b", "c"].map { ChangeRequest(source: "/ana/\($0)", tag: "Recibos") }, id: "ia-1", isOn: true)
        let result = item.renamingTags(["/ana/a": "Escola", "/ana/c": "escola"])
        #expect(result.map(\.title) == ["Tag Escola", "Tag Recibos"] && result[0].paths == ["/ana/a", "/ana/c"] && result.allSatisfy { $0.isOn && $0.id.hasPrefix("ia-1") })
    }

    @Test func pagamentoPesaMaisQueAula() {
        #expect(TagAdvisor.file("Pagamento aulas dezembro.xlsx") == "Recibos" && TagAdvisor.file("Aula 3 de física.pdf") == "Faculdade" && TagAdvisor.file("foto.png") == nil)
        #expect(TagAdvisor.folder("Pagamentos da faculdade", holdsCode: false) == "Recibos" && TagAdvisor.folder("Coisas", holdsCode: false) == nil)
    }

    @Test func candidatosSaoPastasESoltosDosLugares() throws {
        try withTree { folder in
            try write(folder, "ana/Documents/A/B/c"); try write(folder, "ana/Downloads/x.pdf"); try write(folder, "ana/Library/y")
            let scan = DiskScanner(root: folder.path, looseFolders: DiskReport.looseFolders(home: "/ana")).run()
            #expect(Set(DiskReport.tagCandidates(scan, home: "/ana")) == ["/ana/Documents/A", "/ana/Downloads/x.pdf"])
        }
    }
}

@Test func nomesDeNuvemSemMostrarAConta() {
    #expect(FolderKnowledge.cloudName("GoogleDrive-ana@exemplo.com") == "Google Drive")
    #expect(FolderKnowledge.cloudName("com~apple~CloudDocs") == "iCloud Drive")
}
