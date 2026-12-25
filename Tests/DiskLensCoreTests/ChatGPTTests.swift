import Foundation
import Security
import Testing
@testable import DiskLensCore

/// Uma OpenAI de mentira: nenhum teste sai deste Mac nem toca nas Chaves.
private final class FakeOpenAI: Network, SecretStore, @unchecked Sendable {
    let key: SecKey, publicKey: Data
    private let lock = NSLock()
    private var saved: Data?, seen: [(url: String, form: [String: String], auth: String?)] = [], opened: [[String: String]] = []
    // o que cada teste muda
    var claims: [String: Any] = [:], scope = OAuth.scopes, algorithm = "RS256", signer: SecKey?
    var callback: (inout [String: String]) -> Void = { _ in }
    var visitsFirst: [String] = [], refreshAnswer: (Int, String)?, expiresIn = 3600.0, lines: [String] = [], linesStatus = 200, revokeStatus = 200, saveFails = false

    init() {
        key = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil)!
        publicKey = SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(key)!, nil)! as Data
    }

    func load() -> Data? { lock.withLock { saved } }
    func save(_ data: Data) throws { try lock.withLock { if saveFails { throw ChatGPTError.storage("teste") }; saved = data } }
    var session: StoredSession { try! JSONDecoder().decode(StoredSession.self, from: load()!) }
    func store(_ session: StoredSession) { lock.withLock { saved = try! JSONEncoder().encode(session) } }
    var requests: [(url: String, form: [String: String], auth: String?)] { lock.withLock { seen } }
    var visits: [[String: String]] { lock.withLock { opened } }

    /// Faz o papel do navegador: a pessoa autoriza e o navegador volta para o app.
    func open(_ url: URL) {
        let asked = OAuth.query(url.absoluteString)
        lock.withLock { opened.append(asked) }
        var answer = ["code": "codigo", "state": asked["state"]!, "scope": scope]
        if asked["client_id"] == OAuth.newClient { answer["client_id"] = "oaiapp_1" }
        callback(&answer)
        let first = visitsFirst, target = asked["redirect_uri"]! + "?" + OAuth.form(answer)
        Task.detached {
            for path in first { _ = try? await URLSession.shared.data(from: URL(string: asked["redirect_uri"]!.replacingOccurrences(of: OAuth.callbackPath, with: "") + path)!) }
            _ = try? await URLSession.shared.data(from: URL(string: target)!)
        }
    }

    func token(nonce: String?, client: String) -> String {
        var body: [String: Any] = ["iss": OAuth.issuer, "aud": client, "sub": "pessoa-1", "email": "ana@exemplo.com", "exp": Date.now.timeIntervalSince1970 + 3600, "nonce": nonce ?? ""]
        body.merge(claims) { $1 }
        let head = try! JSONSerialization.data(withJSONObject: ["alg": algorithm, "kid": "k1"]).base64URL, text = head + "." + (try! JSONSerialization.data(withJSONObject: body)).base64URL
        return text + "." + (SecKeyCreateSignature(signer ?? key, .rsaSignatureMessagePKCS1v15SHA256, Data(text.utf8) as CFData, nil)! as Data).base64URL
    }

    func data(_ request: URLRequest) async throws -> (Data, Int) {
        let url = request.url!.absoluteString, form = request.httpBody.map { OAuth.query("?" + String(decoding: $0, as: UTF8.self)) } ?? [:]
        lock.withLock { seen.append((url, form, request.value(forHTTPHeaderField: "Authorization"))) }
        func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }
        switch url {
        case OAuth.keys.absoluteString:
            // tira n e e da chave: SEQUENCE { INTEGER n (257 bytes, com zero na frente), INTEGER e }
            let modulus = publicKey.subdata(in: 9..<265), exponent = publicKey.suffix(3)
            return (json(["keys": [["kty": "RSA", "kid": "k1", "n": modulus.base64URL, "e": Data(exponent).base64URL]]]), 200)
        case OAuth.token.absoluteString where form["grant_type"] == "refresh_token":
            try await Task.sleep(for: .milliseconds(80))
            if let answer = refreshAnswer { return (Data(answer.1.utf8), answer.0) }
            return (json(["access_token": "acesso-2", "refresh_token": "renova-2", "expires_in": 3600, "scope": scope]), 200)
        case OAuth.token.absoluteString:
            let nonce = visits.last?["nonce"]
            return (json(["access_token": "acesso-1", "refresh_token": "renova-1", "id_token": token(nonce: nonce, client: form["client_id"]!), "expires_in": expiresIn, "scope": scope]), 200)
        case OAuth.revoke.absoluteString: return (Data(), revokeStatus)
        case OAuth.resource + "/models": return (json(["models": [["slug": "gpt-a", "display_name": "GPT A", "visibility": "list"], ["slug": "interno", "visibility": "hide"]]]), 200)
        default: return (Data(), 404)
        }
    }

    func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, Error>, Int) {
        let list = lines
        lock.withLock { seen.append((request.url!.absoluteString, ["corpo": String(decoding: request.httpBody ?? Data(), as: UTF8.self)], request.value(forHTTPHeaderField: "Authorization"))) }
        return (AsyncThrowingStream { continuation in list.forEach { continuation.yield($0) }; continuation.finish() }, linesStatus)
    }

    func client() -> ChatGPT { ChatGPT(store: self, network: self) { [self] in open($0) } }
}

private func signedIn(expires: Double = 3600, scopes: String = OAuth.scopes) -> FakeOpenAI {
    let fake = FakeOpenAI()
    var session = StoredSession(hostID: "urn:uuid:teste", clientID: "oaiapp_1", subject: "pessoa-1", email: "ana@exemplo.com")
    session.accessToken = "acesso-1"; session.refreshToken = "renova-1"; session.idToken = "id-antigo"
    session.expires = .now.addingTimeInterval(expires); session.scopes = scopes.split(separator: " ").map(String.init)
    fake.store(session)
    return fake
}

@Suite(.serialized) struct LoginDoChatGPT {
    @Test func desafioIgualAoDaNorma() { // exemplo do RFC 7636
        #expect(OAuth.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func primeiroLoginRegistraEGuarda() async throws {
        let fake = FakeOpenAI(), status = try await fake.client().signIn()
        #expect(status.isSignedIn && status.canUsePlan && status.email == "ana@exemplo.com")
        let asked = try #require(fake.visits.first), exchange = try #require(fake.requests.first { $0.form["grant_type"] == "authorization_code" })
        #expect(asked["client_id"] == OAuth.newClient && asked["agent_name_hint"] == "Disk Lens" && asked["code_challenge_method"] == "S256" && asked["redirect_uri"]!.hasPrefix("http://127.0.0.1:"))
        #expect(exchange.form["client_id"] == "oaiapp_1" && exchange.form["redirect_uri"] == asked["redirect_uri"] && OAuth.challenge(exchange.form["code_verifier"]!) == asked["code_challenge"])
        #expect(asked["code_verifier"] == nil && fake.session.clientID == "oaiapp_1" && fake.session.refreshToken == "renova-1" && fake.session.hostID == asked["ext_agent_host_id"])
    }

    @Test func proximoLoginUsaOMesmoRegistro() async throws {
        let fake = signedIn()
        _ = try await fake.client().signIn()
        let asked = try #require(fake.visits.first)
        #expect(asked["client_id"] == "oaiapp_1" && asked["agent_name_hint"] == nil && asked["id_token_hint"] == "id-antigo" && asked["ext_agent_host_id"] == "urn:uuid:teste")
    }

    @Test func visitaEstranhaNaoDerrubaOLogin() async throws {
        let fake = FakeOpenAI(); fake.visitsFirst = ["/", "/auth/callback?code=x&state=errado", "/auth/callback?error=access_denied&state=errado"]
        #expect(try await fake.client().signIn().isSignedIn)
    }

    @Test func recusarNaoTrocaCodigo() async throws {
        let fake = FakeOpenAI(); fake.callback = { $0 = ["error": "access_denied", "state": $0["state"]!] }
        await #expect(throws: ChatGPTError.declined) { try await fake.client().signIn() }
        #expect(fake.requests.isEmpty && !fake.session.isSignedIn)
    }

    @Test func registroIncompletoOuDeOutroParam() async throws {
        let fake = FakeOpenAI(); fake.callback = { $0["client_id"] = nil }
        await #expect(throws: ChatGPTError.invalid("o registro do app ficou incompleto")) { try await fake.client().signIn() }
        let other = signedIn(); other.callback = { $0["client_id"] = "oaiapp_outro" }
        await #expect(throws: ChatGPTError.invalid("a resposta é de outro registro")) { try await other.client().signIn() }
        #expect(other.session.accessToken == "acesso-1")
    }

    @Test func identidadeFalsaNaoEntra() async throws {
        let stranger = FakeOpenAI().key
        let changes: [(FakeOpenAI) -> Void] = [
            { $0.claims = ["nonce": "outro"] }, { $0.claims = ["aud": "outro-app"] }, { $0.claims = ["iss": "https://exemplo.com"] },
            { $0.claims = ["exp": Date.now.timeIntervalSince1970 - 900] }, { $0.claims = ["sub": ""] }, { $0.algorithm = "none" }, { $0.algorithm = "HS256" }, { $0.signer = stranger },
        ]
        for (index, change) in changes.enumerated() {
            let fake = FakeOpenAI(); change(fake)
            await #expect(throws: ChatGPTError.self, "caso \(index)") { try await fake.client().signIn() }
            #expect(!fake.session.isSignedIn, "caso \(index)")
        }
    }

    @Test func outraContaNaoSubstituiAAtual() async throws {
        let fake = signedIn(); fake.claims = ["sub": "pessoa-2"]
        await #expect(throws: ChatGPTError.invalid("você entrou com outra conta")) { try await fake.client().signIn() }
        #expect(fake.session.subject == "pessoa-1" && fake.session.refreshToken == "renova-1")
    }

    @Test func entrarSemPermitirOPlano() async throws {
        let fake = FakeOpenAI(); fake.scope = "openid profile email"
        let client = fake.client(), status = try await client.signIn()
        #expect(status.isSignedIn && !status.canUsePlan)
        await #expect(throws: ChatGPTError.planNotAllowed) { try await client.models() }
    }

    @Test func cancelarLiberaAPorta() async throws {
        let task = Task { try await ChatGPT(store: FakeOpenAI(), network: FakeOpenAI()) { _ in }.signIn() }
        try await Task.sleep(for: .milliseconds(150)); task.cancel()
        await #expect(throws: ChatGPTError.cancelled) { try await task.value }
        let server = try CallbackServer(); server.stop()
    }
}

@Suite struct SessaoDoChatGPT {
    @Test func renovaUmaVezParaVariosPedidos() async throws {
        let fake = signedIn(expires: 10), client = fake.client()
        async let a = client.models(), b = client.models(), c = client.models()
        #expect(try await [a, b, c].allSatisfy { $0 == [ChatGPT.Model(id: "gpt-a", name: "GPT A")] })
        #expect(fake.requests.filter { $0.form["grant_type"] == "refresh_token" }.count == 1)
        #expect(fake.requests.filter { $0.url.hasSuffix("/models") }.allSatisfy { $0.auth == "Bearer acesso-2" } && fake.session.refreshToken == "renova-2")
    }

    @Test func sessaoVencidaPedeLoginERedeForaNao() async throws {
        let ended = signedIn(expires: 10); ended.refreshAnswer = (400, #"{"error":"invalid_grant"}"#)
        await #expect(throws: ChatGPTError.signedOut) { try await ended.client().models() }
        #expect(!ended.session.isSignedIn && ended.session.clientID == "oaiapp_1")
        let down = signedIn(expires: 10); down.refreshAnswer = (503, "")
        await #expect(throws: ChatGPTError.self) { try await down.client().models() }
        #expect(down.session.refreshToken == "renova-1")
    }

    @Test func sairRevogaEGuardaORegistro() async throws {
        let fake = signedIn()
        #expect(try await fake.client().signOut())
        let sent = try #require(fake.requests.first { $0.url == OAuth.revoke.absoluteString })
        #expect(sent.form["token"] == "renova-1" && !fake.session.isSignedIn && fake.session.idToken == nil && fake.session.clientID == "oaiapp_1" && fake.session.hostID == "urn:uuid:teste")
    }

    @Test func respostaChegaAosPoucos() async throws {
        let fake = signedIn()
        fake.lines = ["event: x", #"data: {"type":"response.output_text.delta","delta":"Olá, "}"#, "", #"data: {"type":"response.output_text.delta","delta":"mundo"}"#, #"data: {"type":"response.completed"}"#]
        #expect(try await fake.client().reply(model: "gpt-a", instructions: "teste", [.init(.user, "oi")]) == "Olá, mundo")
        let body = try JSONSerialization.jsonObject(with: Data(fake.requests.last!.form["corpo"]!.utf8)) as! [String: Any]
        #expect(body["store"] as? Bool == false && body["stream"] as? Bool == true && Set(body.keys) == ["model", "instructions", "store", "stream", "input"])
    }

    @Test func respostaIncompletaNaoVale() async throws {
        let cut = signedIn(); cut.lines = [#"data: {"type":"response.output_text.delta","delta":"meia"}"#]
        await #expect(throws: ChatGPTError.unavailable("A resposta parou no meio.")) { try await cut.client().reply(model: "m", instructions: "", []) }
        let limit = signedIn(); limit.lines = [#"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}"#]
        await #expect(throws: ChatGPTError.limitReached) { try await limit.client().reply(model: "m", instructions: "", []) }
        let refused = signedIn(); refused.linesStatus = 403; refused.lines = [#"{"error":{"code":"subscription_sharing_user_not_eligible"}}"#]
        await #expect(throws: ChatGPTError.notEligible) { try await refused.client().reply(model: "m", instructions: "", []) }
    }

    @Test func nenhumTokenVaiNoEndereco() async throws {
        let fake = signedIn(expires: 10), client = fake.client()
        _ = try await client.models(); _ = try await client.signOut()
        #expect(fake.requests.allSatisfy { !$0.url.contains("acesso") && !$0.url.contains("renova") })
    }
}
