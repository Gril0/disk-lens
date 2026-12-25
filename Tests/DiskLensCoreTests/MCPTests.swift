import Foundation
import Testing
@testable import DiskLensCore

private let echo = MCPServer(version: "1") { tool, arguments in ToolReply("\(tool) \(String(decoding: arguments, as: UTF8.self))") }

private func ask(_ text: String, _ server: MCPServer = echo) async -> (json: [String: Any], status: Int) {
    let response = await server.respond(to: Data(text.utf8))
    return ((response.body.flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any] ?? [:], response.status)
}
private func result(_ answer: (json: [String: Any], status: Int)) -> [String: Any] { answer.json["result"] as? [String: Any] ?? [:] }
private func code(_ answer: (json: [String: Any], status: Int)) -> Int? { (answer.json["error"] as? [String: Any])?["code"] as? Int }
private let meta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}"#

@Suite struct ProtocoloMCP {
    @Test func clienteAntigoComecaComInitialize() async {
        let known = result(await ask(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#))
        #expect(known["protocolVersion"] as? String == "2025-06-18" && known["resultType"] == nil && (known["serverInfo"] as? [String: Any])?["name"] as? String == "disk-lens")
        #expect(result(await ask(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1900-01-01"}}"#))["protocolVersion"] as? String == "2025-11-25")
        let notice = await echo.respond(to: Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
        #expect(notice.body == nil && notice.status == 202)
        #expect(result(await ask(#"{"jsonrpc":"2.0","id":"a","method":"ping"}"#)).isEmpty)
    }

    @Test func clienteAtualVaiDireto() async {
        let found = result(await ask(#"{"jsonrpc":"2.0","id":"d","method":"server/discover","params":{\#(meta)}}"#))
        #expect(found["supportedVersions"] as? [String] == ["2026-07-28"] && found["resultType"] as? String == "complete" && found["ttlMs"] != nil && found["cacheScope"] as? String == "private")
        let tools = result(await ask(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{\#(meta)}}"#))
        #expect((tools["tools"] as? [[String: Any]])?.count == 4 && tools["resultType"] as? String == "complete")
        let old = await ask(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2030-01-01"}}}"#)
        #expect(code(old) == -32022 && old.status == 400)
    }

    @Test func ferramentasSoLeemOuPropoem() {
        #expect(Set(DiskTools.definitions.compactMap { $0["name"] as? String }) == DiskTools.names)
        let writes = DiskTools.definitions.filter { ($0["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool != true }.compactMap { $0["name"] as? String }
        #expect(writes == ["propor_mudancas"])
        for word in ["aprov", "execut", "apag", "remov", "regra"] { #expect(!DiskTools.names.contains { $0.contains(word) }) }
    }

    @Test func errosDoProtocolo() async {
        #expect(code(await ask("nada")) == -32700)
        #expect(code(await ask("[]")) == -32600)
        #expect(code(await ask(#"{"jsonrpc":"2.0","id":null,"method":"ping"}"#)) == -32600)
        #expect(code(await ask(#"{"jsonrpc":"2.0","id":1,"method":"resources/list"}"#)) == -32601)
        #expect(code(await ask(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"apagar"}}"#)) == -32602)
        let answer = await echo.respond(to: Data("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"buscar_no_disco\",\"arguments\":{\"texto\":\"a\\nb\"}}}".utf8))
        #expect(answer.body?.contains(10) == false) // uma linha por mensagem
    }
}

@Suite struct MesaDeFerramentas {
    private final class Box: @unchecked Sendable { var proposals: [DiskBriefing.Proposal] = [], sharing = Sharing(names: true, sizes: true) }

    private func desk(_ folder: URL, _ box: Box) throws -> ToolDesk {
        for path in ["ana/Downloads/fatura.pdf", "ana/Documents/Escola/lista.pdf", "ana/Movies/ferias.mp4"] { try write(folder, path) }
        let scan = DiskScanner(root: folder.path, looseFolders: DiskReport.looseFolders(home: "/ana")).run()
        let report = DiskReport(scan: scan, estimate: .init(totalBytes: 9, freeBytes: 1, items: 1), home: "/ana")
        return ToolDesk(snapshot: { .init(report: report, sharing: box.sharing, preferences: .init(), date: .now) }, search: { text, report in report.search(text) }, receive: { box.proposals += $0; return $0.count })
    }
    private func temporary() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("disk-lens-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func propostaPrecisaDoResumoCerto() async throws {
        let folder = try temporary(), box = Box(); defer { try? FileManager.default.removeItem(at: folder) }
        let desk = try desk(folder, box)
        func propose(_ id: String, _ item: String) async -> ToolReply { await desk.call("propor_mudancas", Data(#"{"resumo":"\#(id)","propostas":[{"tipo":"mover","titulo":"Guardar","itens":["\#(item)"],"lugar":"Documentos","pasta":"Casa"}]}"#.utf8)) }
        #expect(await propose("r1", "a1").isError)
        let text = await desk.call("resumo_do_disco", Data("{}".utf8)).text, id = String(text.split(separator: "\n")[0].dropFirst("Código do resumo: ".count))
        #expect(text.contains("fatura.pdf") && !text.contains("/ana"))
        #expect(await propose(id, "a99").isError && box.proposals.isEmpty) // código inventado
        #expect(await !propose(id, "a1").isError && box.proposals.count == 1)
        for _ in 0..<8 { _ = await desk.call("resumo_do_disco", Data()) }
        #expect(await propose(id, "a1").isError) // resumo velho não serve mais
    }

    @Test func respeitaOQueAPessoaLiberou() async throws {
        let folder = try temporary(), box = Box(); defer { try? FileManager.default.removeItem(at: folder) }
        let desk = try desk(folder, box)
        func search(_ text: String) async -> ToolReply { await desk.call("buscar_no_disco", Data(#"{"texto":"\#(text)"}"#.utf8)) }
        #expect(await search("escola").text.contains(#""onde":"Documentos""#))
        #expect(await search("a").isError)
        box.sharing = Sharing(names: true, sizes: true, hiddenPlaces: ["Documentos"])
        #expect(await !search("escola").text.contains("Escola"))
        box.sharing = Sharing(names: false, sizes: true)
        #expect(await search("escola").isError)
        #expect(await desk.call("maiores_arquivos", Data()).isError)
        box.sharing = Sharing(names: false, sizes: false)
        #expect(await desk.call("resumo_do_disco", Data()).isError)
        #expect(await desk.call("aprovar", Data()).isError)
    }

    @Test func lugarSemCaminhoNemConta() {
        #expect(ToolDesk.place("/ana/Documents/Escola/a.pdf", "/ana") == "Documentos › Escola")
        #expect(ToolDesk.place("/ana/Library/CloudStorage/GoogleDrive-ana@x.com/Meu Drive/a.pdf", "/ana") == "Google Drive › Meu Drive")
    }

    @Test func soqueteSoParaEsteUsuario() async throws {
        let path = "/tmp/disk-lens-\(UUID().uuidString.prefix(8)).sock"
        let server = try LocalSocket.Server(path) { tool, arguments in ToolReply("\(tool) \(String(decoding: arguments, as: UTF8.self))\nção", isError: true) }
        #expect((try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int).map { $0 & 0o077 } == 0)
        let reply = try await Task.detached { try LocalSocket.ask(path, "x", Data(#"{"a":1}"#.utf8)) }.value
        #expect(reply == ToolReply("x {\"a\":1}\nção", isError: true))
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
        await #expect(throws: LocalSocket.Problem.self) { try await Task.detached { try LocalSocket.ask(path, "x", Data()) }.value }
    }
}
