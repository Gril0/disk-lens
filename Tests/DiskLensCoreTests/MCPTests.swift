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

    /// O que a extensão e o plugin prometem precisa ser o que a ponte entrega.
    @Test func extensaoEPluginBatemComAPonte() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func json(_ path: String) throws -> [String: Any] { try #require(JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent(path))) as? [String: Any]) }
        let manifest = try json("extension/manifest.json"), tools = try #require(manifest["tools"] as? [[String: Any]]), server = try #require(manifest["server"] as? [String: Any])
        #expect(Set(tools.compactMap { $0["name"] as? String }) == DiskTools.names)
        #expect(server["entry_point"] as? String == "server/ponte.sh" && (server["mcp_config"] as? [String: Any])?["args"] as? [String] == ["${__dirname}/server/ponte.sh"])
        #expect(try (json("plugin/.mcp.json")["mcpServers"] as? [String: Any])?.keys.sorted() == ["disk-lens"])
        #expect(FileManager.default.isExecutableFile(atPath: root.appendingPathComponent("plugin/scripts/ponte.sh").path))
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

@Suite struct MCPPelaRede {
    private let token = "dl_certo"
    private var gate: HTTPGate { HTTPGate(token: token, server: echo) }
    private func request(_ body: String = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#, _ change: (inout HTTPRequest) -> Void = { _ in }) -> HTTPRequest {
        var request = HTTPRequest(method: "POST", path: "/mcp", headers: ["authorization": "Bearer dl_certo", "content-type": "application/json"], body: Data(body.utf8))
        change(&request)
        return request
    }

    @Test func soEntraComOToken() async {
        #expect(await gate.respond(to: request()).status == 200)
        for value in [nil, "dl_certo", "Bearer dl_cert", "Bearer dl_certo2", "Bearer ", "Basic dl_certo"] { #expect(await gate.respond(to: request { $0.headers["authorization"] = value }).status == 401, "\(value ?? "nada")") }
        #expect(HTTPGate.isSame([1, 2], [1, 2]) && !HTTPGate.isSame([], [1]) && !HTTPGate.isSame([1, 2, 3], [1, 2]))
    }

    @Test func tentativasDemaisBloqueiamPorUmMinuto() async {
        let gate = gate, start = Date.now
        for _ in 0..<10 { #expect(await gate.respond(to: request { $0.headers["authorization"] = "Bearer x" }, now: start).status == 401) }
        #expect(await gate.respond(to: request(), now: start.addingTimeInterval(5)).status == 429)
        #expect(await gate.respond(to: request(), now: start.addingTimeInterval(61)).status == 200)
    }

    @Test func navegadorEPedidoEstranhoSaoRecusados() async {
        #expect(await gate.respond(to: request { $0.headers["origin"] = "http://192.168.0.9" }).status == 403)
        #expect(await gate.respond(to: request { $0.method = "GET" }).status == 405)
        #expect(await gate.respond(to: request { $0.path = "/" }).status == 404)
        #expect(await gate.respond(to: request { $0.headers["content-type"] = "text/plain" }).status == 415)
        #expect(await gate.respond(to: request(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)).status == 202)
    }

    @Test func cabecalhosDaVersaoAtualPrecisamBater() async {
        let body = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"resumo_do_disco","arguments":{},\#(meta)}}"#
        let good = ["mcp-protocol-version": "2026-07-28", "mcp-method": "tools/call", "mcp-name": "resumo_do_disco"]
        #expect(await gate.respond(to: request(body) { $0.headers.merge(good) { $1 } }).status == 200)
        for name in good.keys { #expect(await gate.respond(to: request(body) { $0.headers.merge(good) { $1 }; $0.headers[name] = nil }).status == 400, "sem \(name)") }
        #expect(await gate.respond(to: request { $0.headers["mcp-protocol-version"] = "2025-06-18" }).status == 200)
        #expect(await gate.respond(to: request { $0.headers["mcp-protocol-version"] = "1999-01-01" }).status == 400)
    }

    @Test func soEnderecoDeRedeParticular() {
        for text in ["192.168.0.20", " 10.0.0.5 ", "172.16.1.1", "100.100.1.2", "127.0.0.1", "fd00::1", "::1", "::ffff:192.168.0.20"] { #expect(PeerAddress(text) != nil, "\(text)") }
        for text in ["8.8.8.8", "172.32.0.1", "192.168.0", "10.1", "2001:4860::1", "casa.local", "", "192.168.0.0/24", "0.0.0.0", "::"] { #expect(PeerAddress(text) == nil, "\(text)") }
        #expect(PeerAddress("::ffff:192.168.0.20") == PeerAddress("192.168.0.20") && PeerAddress("192.168.0.20") != PeerAddress("192.168.0.21"))
    }

    @Test func leituraDoPedido() {
        func parse(_ text: String) -> NetworkServer.Parsed { NetworkServer.parse(Data(text.utf8)) }
        #expect(parse("POST /mcp?x=1 HTTP/1.1\r\nContent-Length: 2\r\nA: b\r\n\r\n{}") == .complete(HTTPRequest(method: "POST", path: "/mcp", headers: ["content-length": "2", "a": "b"], body: Data("{}".utf8))))
        #expect(parse("POST /mcp HTTP/1.1\r\nContent-Length: 5\r\n\r\n{}") == .incomplete && parse("POST /mcp HTTP/1.1\r\nA: b") == .incomplete)
        #expect(parse("POST /mcp HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n") == .refused(411) && parse("POST /mcp HTTP/1.1\r\nContent-Length: 999999999\r\n\r\n") == .refused(413))
        #expect(parse("POST /mcp HTTP/1.1\r\nA: b\r\na: c\r\n\r\n") == .refused(400) && parse("POST /mcp HTTP/1.1\r\nContent-Length: -1\r\n\r\n") == .refused(400) && parse(String(repeating: "a", count: 20_000)) == .refused(431))
    }

    @Test func conexaoDeVerdadeSoDoEnderecoCerto() async throws {
        func open(_ address: String) async throws -> (NetworkServer, UInt16) {
            let (states, feed) = AsyncStream.makeStream(of: NetworkServer.State.self)
            let server = try NetworkServer(port: 0, allowed: #require(PeerAddress(address)), token: token, version: "1", call: { tool, _ in ToolReply(tool) }) { feed.yield($0) }
            guard case let .ready(port)? = await states.first(where: { if case .ready = $0 { true } else { false } }) else { throw CocoaError(.featureUnsupported) }
            return (server, port)
        }
        func ask(_ port: UInt16) async throws -> Int? {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!, timeoutInterval: 5)
            request.httpMethod = "POST"; request.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#.utf8)
            request.setValue("Bearer dl_certo", forHTTPHeaderField: "Authorization"); request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            return (try await URLSession(configuration: .ephemeral).data(for: request).1 as? HTTPURLResponse)?.statusCode
        }
        let (server, port) = try await open("127.0.0.1")
        #expect(try await ask(port) == 200)
        server.stop()
        let (other, otherPort) = try await open("192.168.77.77")
        await #expect(throws: URLError.self) { _ = try await ask(otherPort) } // token certo, endereço errado
        other.stop()
        #expect(NetworkServer.newToken() != NetworkServer.newToken() && NetworkServer.newToken().count > 40)
    }
}
