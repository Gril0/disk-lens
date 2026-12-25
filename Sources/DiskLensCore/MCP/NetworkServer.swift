import Foundation
import Network
import Security

/// Um endereço IP escrito pela pessoa, só de rede particular.
public struct PeerAddress: Sendable, Equatable {
    public let text: String
    private let bytes: Data

    /// nil quando não é um IP ou quando é da internet
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // o sistema aceita formas curtas, como "10.1": aqui só a escrita completa
        if let address = IPv4Address(text), text.split(separator: ".", omittingEmptySubsequences: false).count == 4 { self.init(bytes: address.rawValue, text) } else if text.contains(":"), !text.contains("%"), let address = IPv6Address(text) { self.init(bytes: address.asIPv4?.rawValue ?? address.rawValue, text) } else { return nil }
        guard isPrivate else { return nil }
    }

    /// quem está do outro lado da conexão
    init?(_ endpoint: NWEndpoint) {
        guard case let .hostPort(host, _) = endpoint else { return nil }
        switch host {
        case let .ipv4(address): self.init(bytes: address.rawValue, "\(address)")
        case let .ipv6(address): self.init(bytes: address.asIPv4?.rawValue ?? address.rawValue, "\(address)")
        default: return nil
        }
    }

    private init(bytes: Data, _ text: String) { self.bytes = bytes; self.text = text }

    /// casa, escritório, VPN (100.64/10, usada pelo Tailscale) ou este Mac
    private var isPrivate: Bool {
        let part = [UInt8](bytes)
        if part.count == 4 {
            return part[0] == 10 || part[0] == 127 || (part[0] == 172 && (16...31).contains(part[1])) || (part[0] == 192 && part[1] == 168) || (part[0] == 100 && (64...127).contains(part[1])) || (part[0] == 169 && part[1] == 254)
        }
        return part[0] & 0xFE == 0xFC || (part[0] == 0xFE && part[1] & 0xC0 == 0x80) || (part.dropLast().allSatisfy { $0 == 0 } && part[15] == 1)
    }

    public static func == (one: PeerAddress, other: PeerAddress) -> Bool { one.bytes == other.bytes }
}

struct HTTPRequest: Sendable, Equatable {
    var method: String, path: String, headers: [String: String], body: Data
}

struct HTTPResponse: Sendable { var status: Int, headers: [String: String] = [:], body: Data? = nil }

/// Quem entra pela rede: confere o token e as regras do MCP por HTTP antes de repassar.
actor HTTPGate {
    private let token: [UInt8], server: MCPServer
    /// horários dos últimos tokens errados
    private var failures: [Date] = []

    init(token: String, server: MCPServer) { self.token = Array(token.utf8); self.server = server }

    func respond(to request: HTTPRequest, now: Date = .now) async -> HTTPResponse {
        // página aberta em um navegador não fala com o app, nem com o token
        if request.headers["origin"] != nil { return HTTPResponse(status: 403) }
        failures.removeAll { now.timeIntervalSince($0) > 60 }
        guard failures.count < 10 else { return HTTPResponse(status: 429, headers: ["Retry-After": "60"]) }
        guard let sent = request.headers["authorization"], sent.lowercased().hasPrefix("bearer "), Self.isSame(Array(sent.dropFirst(7).utf8), token) else {
            failures.append(now)
            return HTTPResponse(status: 401, headers: ["WWW-Authenticate": "Bearer"])
        }
        guard request.path == "/mcp" else { return HTTPResponse(status: 404) }
        guard request.method == "POST" else { return HTTPResponse(status: 405, headers: ["Allow": "POST"]) }
        guard request.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else { return HTTPResponse(status: 415) }
        if let problem = Self.headerProblem(request) { return json(problem) }
        return json(await server.respond(to: request.body))
    }

    private func json(_ response: MCPServer.Response) -> HTTPResponse {
        HTTPResponse(status: response.status, headers: response.body == nil ? [:] : ["Content-Type": "application/json"], body: response.body)
    }

    /// Na versão atual, os cabeçalhos repetem o que está na mensagem e precisam bater com ela.
    private static func headerProblem(_ request: HTTPRequest) -> MCPServer.Response? {
        let message = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:], params = message["params"] as? [String: Any]
        let inBody = (params?["_meta"] as? [String: Any])?[MCPServer.versionKey] as? String, header = request.headers["mcp-protocol-version"]
        if let header, header != MCPServer.modern, !MCPServer.legacy.contains(header) {
            return MCPServer.failure(message["id"], -32022, "Unsupported protocol version", 400, ["supported": [MCPServer.modern] + MCPServer.legacy, "requested": header])
        }
        guard inBody != nil || header == MCPServer.modern, message["id"] != nil else { return nil }
        let matches = header == inBody && request.headers["mcp-method"] == message["method"] as? String
            && (message["method"] as? String != "tools/call" || request.headers["mcp-name"] == params?["name"] as? String)
        return matches ? nil : MCPServer.failure(message["id"], -32020, "Header mismatch", 400)
    }

    /// Leva o mesmo tempo para qualquer erro: não dá para descobrir o token letra por letra.
    static func isSame(_ one: [UInt8], _ other: [UInt8]) -> Bool {
        var difference = one.count ^ other.count
        for index in other.indices { difference |= Int((index < one.count ? one[index] : 0) ^ other[index]) }
        return difference == 0
    }
}

/// MCP pela rede. Só um endereço consegue conectar; os outros são desligados sem resposta.
public final class NetworkServer: @unchecked Sendable {
    public enum State: Sendable, Equatable { case ready(UInt16), failed(String) }
    private let listener: NWListener, gate: HTTPGate, allowed: PeerAddress, queue = DispatchQueue(label: "disk-lens.rede")
    private var open = 0
    private let closed: AsyncStream<Never>.Continuation, whenClosed: AsyncStream<Never>
    private static let bodyLimit = 262_144, headLimit = 16_384

    public init(port: UInt16, allowed: PeerAddress, token: String, version: String, call: @escaping @Sendable (String, Data) async -> ToolReply, changed: @escaping @Sendable (State) -> Void) throws {
        let settings = NWParameters.tcp
        settings.allowLocalEndpointReuse = true // conexões recém-fechadas não seguram a porta ao reabrir
        listener = try NWListener(using: settings, on: port == 0 ? .any : NWEndpoint.Port(rawValue: port)!)
        gate = HTTPGate(token: token, server: MCPServer(version: version, call: call))
        self.allowed = allowed
        (whenClosed, closed) = AsyncStream.makeStream(of: Never.self)
        listener.stateUpdateHandler = { [weak listener, closed] state in
            switch state {
            case .cancelled: closed.finish()
            case .ready: changed(.ready(listener?.port?.rawValue ?? port))
            case let .failed(error): changed(.failed(error == .posix(.EADDRINUSE) ? "A porta \(port) já está em uso por outro programa." : "A rede não abriu. (\(error.localizedDescription))"))
            case let .waiting(error): changed(.failed(error == .posix(.EADDRINUSE) ? "A porta \(port) já está em uso por outro programa." : "Esperando a rede. (\(error.localizedDescription))"))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: queue)
    }

    public func stop() { listener.cancel() }
    /// Fecha e espera a porta ficar livre.
    public func stopAndWait() async { listener.cancel(); for await _ in whenClosed {} }
    deinit { listener.cancel() }

    public static func newToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { fatalError("sem números aleatórios") }
        return "dl_" + Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private func accept(_ connection: NWConnection) {
        guard let peer = PeerAddress(connection.endpoint), peer == allowed, open < 16 else { connection.cancel(); return }
        open += 1
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled: self?.open -= 1
            case .failed: connection.cancel()
            default: break
            }
        }
        connection.start(queue: queue)
        // quem conecta e não manda nada não segura uma vaga
        queue.asyncAfter(deadline: .now() + 100) { connection.cancel() }
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isDone, error in
            guard let self else { return connection.cancel() }
            let total = received + (data ?? Data())
            switch Self.parse(total) {
            case let .complete(request):
                Task { self.send(connection, await self.gate.respond(to: request)) }
            case let .refused(status): self.send(connection, HTTPResponse(status: status))
            case .incomplete: if isDone || error != nil { connection.cancel() } else { self.read(connection, total) }
            }
        }
    }

    private func send(_ connection: NWConnection, _ response: HTTPResponse) {
        var head = "HTTP/1.1 \(response.status) \(HTTPURLResponse.localizedString(forStatusCode: response.status).filter(\.isASCII))\r\nContent-Length: \(response.body?.count ?? 0)\r\nConnection: close\r\nCache-Control: no-store\r\n"
        for (name, value) in response.headers { head += "\(name): \(value)\r\n" }
        connection.send(content: Data((head + "\r\n").utf8) + (response.body ?? Data()), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    enum Parsed: Equatable { case incomplete, refused(Int), complete(HTTPRequest) }

    static func parse(_ data: Data) -> Parsed {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > headLimit ? .refused(431) : .incomplete }
        guard end.lowerBound - data.startIndex <= headLimit, let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .refused(431) }
        let lines = head.components(separatedBy: "\r\n"), first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return .refused(400) }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .refused(400) }
            let name = line[..<colon].lowercased()
            // cabeçalho repetido confunde quem confere: recusa
            guard !name.isEmpty, !name.contains(" "), headers.updateValue(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces), forKey: name) == nil else { return .refused(400) }
        }
        guard headers["transfer-encoding"] == nil else { return .refused(411) }
        let length = headers["content-length"].map { Int($0) ?? -1 } ?? 0
        guard length >= 0 else { return .refused(400) }
        guard length <= bodyLimit else { return .refused(413) }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        return .complete(HTTPRequest(method: String(first[0]), path: String(first[1].split(separator: "?").first ?? ""), headers: headers, body: Data(body.prefix(length))))
    }
}
