import Foundation

/// A conexão com o ChatGPT: entrar, renovar, sair e pedir respostas usando o plano da própria pessoa.
public actor ChatGPT {
    public struct Status: Equatable, Sendable {
        public var email: String?, isSignedIn = false
        /// a pessoa permitiu gastar o plano dela aqui
        public var canUsePlan = false
        public init() {}
    }
    public struct Model: Identifiable, Hashable, Sendable {
        public let id: String, name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }
    public struct Message: Sendable, Equatable {
        public enum Role: String, Sendable { case user, assistant }
        public let role: Role, text: String
        public init(_ role: Role, _ text: String) { self.role = role; self.text = text }
    }

    private let store: SecretStore, network: Network, openBrowser: @Sendable (URL) -> Void
    private var session: StoredSession?
    /// a chave de renovação só vale uma vez: dois pedidos ao mesmo tempo esperam a mesma renovação
    private var refreshing: Task<String, Error>?

    public init(store: SecretStore = KeychainStore(), network: Network = WebNetwork(), openBrowser: @escaping @Sendable (URL) -> Void) {
        self.store = store; self.network = network; self.openBrowser = openBrowser
    }

    public func status() throws -> Status {
        let session = try current()
        var status = Status()
        status.isSignedIn = session.isSignedIn; status.canUsePlan = session.canUsePlan
        status.email = session.isSignedIn ? session.email : nil
        return status
    }

    // MARK: entrar e sair

    /// Abre o navegador e espera a pessoa autorizar. `asksAgain` repete a pergunta sobre usar o plano.
    public func signIn(asksAgain: Bool = false) async throws -> Status {
        let saved = try current(), server = try CallbackServer()
        try keep(saved) // o identificador deste Mac precisa ser o mesmo nos próximos logins
        defer { server.stop() }
        let attempt = OAuth.Attempt(clientID: saved.clientID ?? OAuth.newClient, hostID: saved.hostID, redirect: server.redirect)
        openBrowser(attempt.url(idToken: saved.idToken, email: saved.email, asksAgain: asksAgain))
        let (code, clientID) = try attempt.read(try await server.wait(state: attempt.state))
        let answer = try await token(["grant_type": "authorization_code", "client_id": clientID, "code": code, "code_verifier": attempt.verifier,
                                      "redirect_uri": attempt.redirect, "resource": OAuth.resource])
        guard let idToken = answer.id_token else { throw ChatGPTError.invalid("faltou a identidade") }
        let (keys, status) = try await network.data(URLRequest(url: OAuth.keys))
        guard status == 200 else { throw ChatGPTError.unavailable("Não deu para conferir a assinatura do login.") }
        let identity = try Identity.verify(idToken, keys: keys, clientID: clientID, nonce: attempt.nonce)
        if !attempt.isNew, let expected = saved.subject, expected != identity.subject { throw ChatGPTError.invalid("você entrou com outra conta") }
        try Task.checkCancellation()
        var session = StoredSession(hostID: saved.hostID, clientID: clientID, subject: identity.subject, email: identity.email)
        session.apply(answer)
        try keep(session)
        return try self.status()
    }

    /// Encerra a sessão na OpenAI e apaga os tokens daqui. Falso quando a OpenAI não confirmou.
    public func signOut() async throws -> Bool {
        var session = try current(), confirmed = true
        refreshing?.cancel(); refreshing = nil
        if let refresh = session.refreshToken, let client = session.clientID {
            confirmed = false
            for wait in [0, 1, 2] where !confirmed {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                confirmed = (try? await network.data(Self.post(OAuth.revoke, ["token": refresh, "token_type_hint": "refresh_token", "client_id": client])).1) == 200
            }
        }
        session.clearTokens()
        try keep(session)
        return confirmed
    }

    /// Esquece também o registro desta conta, para entrar com outra.
    public func forget() async throws -> Bool {
        let confirmed = try await signOut()
        try keep(StoredSession(hostID: try current().hostID))
        return confirmed
    }

    // MARK: pedidos

    public func models() async throws -> [Model] {
        struct List: Decodable { struct Item: Decodable { let slug: String, display_name: String?, visibility: String? }; let models: [Item] }
        let (data, status) = try await network.data(try await authorized(URLRequest(url: URL(string: OAuth.resource + "/models")!)))
        guard status == 200 else { throw try failure(status, data) }
        guard let list = try? JSONDecoder().decode(List.self, from: data) else { throw ChatGPTError.invalid("a lista de modelos veio em formato estranho") }
        return list.models.filter { $0.visibility == "list" }.map { Model(id: $0.slug, name: $0.display_name ?? $0.slug) }
    }

    /// Só vale como resposta quando a OpenAI diz que terminou.
    public func reply(model: String, instructions: String, _ messages: [Message], onText: @Sendable (String) -> Void = { _ in }) async throws -> String {
        var request = URLRequest(url: URL(string: OAuth.resource + "/responses")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "instructions": instructions, "store": false, "stream": true,
                                                                      "input": messages.map { ["role": $0.role.rawValue, "content": $0.text] }] as [String: Any])
        let (lines, status) = try await network.lines(try await authorized(request))
        if status != 200 {
            var body = ""
            for try await line in lines { body += line }
            throw try failure(status, Data(body.utf8))
        }
        var text = ""
        for try await line in lines where line.hasPrefix("data:") {
            guard let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any], let type = event["type"] as? String else { continue }
            switch type {
            case "response.output_text.delta": if let piece = event["delta"] as? String { text += piece; onText(piece) }
            case "response.completed": return text
            case "response.failed", "response.incomplete", "error":
                let answer = event["response"] as? [String: Any], error = (answer?["error"] ?? event["error"]) as? [String: Any]
                throw Self.meaning(status: 200, code: error?["code"] as? String ?? event["code"] as? String ?? type)
            default: break
            }
        }
        throw ChatGPTError.unavailable("A resposta parou no meio.")
    }

    // MARK: tokens

    private func authorized(_ request: URLRequest) async throws -> URLRequest {
        var request = request
        request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        return request
    }

    private func accessToken() async throws -> String {
        let session = try current()
        guard session.isSignedIn else { throw ChatGPTError.signedOut }
        guard session.canUsePlan else { throw ChatGPTError.planNotAllowed }
        if let token = session.accessToken, let expires = session.expires, expires > .now.addingTimeInterval(300) { return token }
        if let refreshing { return try await refreshing.value }
        guard let refresh = session.refreshToken, let client = session.clientID else { throw ChatGPTError.signedOut }
        let task = Task { try await renew(refresh, client) }
        refreshing = task
        defer { if refreshing == task { refreshing = nil } }
        return try await task.value
    }

    private func renew(_ refresh: String, _ client: String) async throws -> String {
        let answer = try await token(["grant_type": "refresh_token", "client_id": client, "refresh_token": refresh, "resource": OAuth.resource])
        var session = try current()
        // a pessoa saiu enquanto a renovação estava no caminho
        guard session.refreshToken == refresh else { throw ChatGPTError.signedOut }
        session.apply(answer)
        try keep(session)
        return answer.access_token
    }

    struct TokenAnswer: Decodable { let access_token: String, refresh_token: String?, id_token: String?, expires_in: Double?, scope: String? }

    private func token(_ form: [String: String]) async throws -> TokenAnswer {
        let (data, status) = try await network.data(Self.post(OAuth.token, form))
        guard status == 200 else { throw try failure(status, data) }
        guard let answer = try? JSONDecoder().decode(TokenAnswer.self, from: data), !answer.access_token.isEmpty else { throw ChatGPTError.invalid("a resposta do login veio em formato estranho") }
        return answer
    }

    /// Lê o erro. Quando a sessão acabou de vez, apaga os tokens; falha de rede não apaga nada.
    private func failure(_ status: Int, _ data: Data) throws -> ChatGPTError {
        let body = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let code = (body["error"] as? [String: Any])?["code"] as? String ?? body["error"] as? String ?? body["code"] as? String ?? ""
        let error = Self.meaning(status: status, code: code)
        if error == .signedOut {
            var session = try current()
            session.clearTokens()
            try keep(session)
        }
        return error
    }

    static func meaning(status: Int, code: String) -> ChatGPTError {
        switch code {
        case "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired", "refresh_token_invalidated", "refresh_token_reused": .signedOut
        case "subscription_sharing_user_not_eligible": .notEligible
        case "subscription_sharing_usage_limit_exceeded": .limitReached
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable": .unavailable("O uso do plano não pôde ser conferido.")
        case "chatpass_v2_scope_not_authorized", "chatpass_v2_invalid_authorization_context": .planNotAllowed
        default: status >= 500 ? .unavailable("O serviço está fora do ar (\(status)).") : .refused(status: status, code: code)
        }
    }

    private static func post(_ url: URL, _ form: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(OAuth.form(form).utf8)
        return request
    }

    // MARK: guardar

    private func current() throws -> StoredSession {
        if let session { return session }
        let saved = try store.load().flatMap { try? JSONDecoder().decode(StoredSession.self, from: $0) }
        let session = saved ?? StoredSession(hostID: "urn:uuid:\(UUID().uuidString.lowercased())")
        self.session = session // só vai para as Chaves quando a pessoa entra
        return session
    }

    private func keep(_ session: StoredSession) throws {
        // fica na memória mesmo se as Chaves falharem: a chave de renovação antiga já não vale
        self.session = session
        try store.save(JSONEncoder().encode(session))
    }
}

private extension StoredSession {
    /// Troca tudo junto: acesso, validade, permissões e a nova chave de renovação.
    mutating func apply(_ answer: ChatGPT.TokenAnswer) {
        accessToken = answer.access_token
        expires = .now.addingTimeInterval(answer.expires_in ?? 3600)
        if let refresh = answer.refresh_token { refreshToken = refresh }
        if let scope = answer.scope { scopes = scope.split(separator: " ").map(String.init) }
        if let id = answer.id_token { idToken = id }
    }
}
