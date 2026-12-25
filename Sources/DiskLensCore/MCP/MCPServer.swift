import Foundation

/// Resposta de uma ferramenta: texto para a IA ler.
public struct ToolReply: Sendable, Equatable {
    public let text: String, isError: Bool
    public init(_ text: String, isError: Bool = false) { self.text = text; self.isError = isError }
}

/// O protocolo MCP, só com ferramentas. Não sabe nada do disco: repassa cada chamada para `call`.
/// Atende a versão atual, sem aperto de mão, e as anteriores, que começam com `initialize`.
public struct MCPServer: Sendable {
    public static let modern = "2026-07-28", legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    static let versionKey = "io.modelcontextprotocol/protocolVersion"

    public struct Response: Sendable { public let body: Data?, status: Int }

    private let version: String
    private let call: @Sendable (_ tool: String, _ arguments: Data) async -> ToolReply

    public init(version: String, call: @escaping @Sendable (String, Data) async -> ToolReply) { self.version = version; self.call = call }

    /// Uma mensagem entra, uma resposta sai. Aviso não tem resposta. `status` é o código para quando o transporte é HTTP.
    public func respond(to message: Data) async -> Response {
        guard let value = try? JSONSerialization.jsonObject(with: message) else { return Self.failure(nil, -32700, "JSON inválido", 400) }
        guard let request = value as? [String: Any], request["jsonrpc"] as? String == "2.0", let method = request["method"] as? String else { return Self.failure(nil, -32600, "Pedido inválido", 400) }
        guard let id = request["id"], id is String || id is NSNumber else {
            return request["id"] == nil ? Response(body: nil, status: 202) : Self.failure(nil, -32600, "Pedido inválido", 400)
        }
        let params = request["params"] as? [String: Any] ?? [:], asked = (params["_meta"] as? [String: Any])?[Self.versionKey] as? String
        if let asked, asked != Self.modern { return Self.failure(id, -32022, "Unsupported protocol version", 400, ["supported": [Self.modern] + Self.legacy, "requested": asked]) }
        let isModern = asked != nil
        func success(_ result: [String: Any]) -> Response {
            var result = result
            if isModern { result["resultType"] = "complete"; result["_meta"] = ["io.modelcontextprotocol/serverInfo": info] }
            return Self.encode(["jsonrpc": "2.0", "id": id, "result": result], 200)
        }
        let cache: [String: Any] = isModern ? ["ttlMs": 3_600_000, "cacheScope": "private"] : [:]
        switch method {
        case "initialize":
            let wanted = params["protocolVersion"] as? String ?? ""
            return success(["protocolVersion": Self.legacy.contains(wanted) ? wanted : Self.legacy[0], "capabilities": ["tools": [:] as [String: Any]], "serverInfo": info, "instructions": DiskTools.instructions])
        case "server/discover":
            return success(["supportedVersions": [Self.modern], "capabilities": ["tools": [:] as [String: Any]], "instructions": DiskTools.instructions].merging(cache) { old, _ in old })
        case "ping": return success([:])
        case "tools/list": return success(["tools": DiskTools.definitions].merging(cache) { old, _ in old })
        case "tools/call":
            guard let name = params["name"] as? String, DiskTools.names.contains(name) else { return Self.failure(id, -32602, "Ferramenta desconhecida", 200) }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let reply = await call(name, (try? JSONSerialization.data(withJSONObject: arguments)) ?? Data("{}".utf8))
            return success(["content": [["type": "text", "text": reply.text]], "isError": reply.isError])
        default: return Self.failure(id, -32601, "Método não encontrado", 404)
        }
    }

    private var info: [String: Any] { ["name": "disk-lens", "title": "Disk Lens", "version": version] }

    static func failure(_ id: Any?, _ code: Int, _ text: String, _ status: Int, _ data: [String: Any]? = nil) -> Response {
        var error: [String: Any] = ["code": code, "message": text]
        if let data { error["data"] = data }
        return encode(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": error], status)
    }

    /// uma linha só: é o que separa as mensagens na ponte local
    private static func encode(_ value: [String: Any], _ status: Int) -> Response {
        Response(body: try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]), status: status)
    }
}
