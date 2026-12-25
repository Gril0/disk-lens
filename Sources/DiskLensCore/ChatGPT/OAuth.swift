import CryptoKit
import Foundation
import Security

/// Problemas do login e da conexão, já com o texto para a pessoa.
public enum ChatGPTError: Error, Equatable, Sendable {
    case cancelled, declined, timedOut, noPort
    /// a resposta do navegador ou do servidor não confere; por segurança, o login para
    case invalid(String)
    /// a sessão acabou: é preciso entrar de novo
    case signedOut
    case planNotAllowed, notEligible, limitReached
    /// rede ou servidor fora do ar; as credenciais ficam guardadas
    case unavailable(String)
    case refused(status: Int, code: String)
    case storage(String)

    public var text: String {
        switch self {
        case .cancelled: "Login cancelado."
        case .declined: "Você não autorizou o Disk Lens. Nada foi conectado."
        case .timedOut: "O login demorou demais e foi encerrado. Tente de novo."
        case .noPort: "Não consegui receber a resposta do navegador. Tente de novo."
        case let .invalid(reason): "O login foi interrompido por segurança: \(reason)."
        case .signedOut: "A sessão terminou. Entre de novo com o ChatGPT."
        case .planNotAllowed: "Você entrou, mas não permitiu usar o plano do ChatGPT."
        case .notEligible: "Esta conta ou plano não pode usar o ChatGPT em outros apps."
        case .limitReached: "O limite de uso do seu plano, ou o deste app, acabou por enquanto."
        case let .unavailable(reason): "Não consegui falar com a OpenAI agora. \(reason)"
        case let .refused(status, code): "A OpenAI recusou o pedido (\(status)\(code.isEmpty ? "" : ", \(code)"))."
        case let .storage(reason): "Não consegui guardar o login nas Chaves do Mac. \(reason)"
        }
    }
}

/// Endereços e nomes do fluxo "Sign in with ChatGPT" para apps abertos e locais.
/// Fonte: developers.openai.com/siwc/token-sharing-open-source
enum OAuth {
    static let issuer = "https://auth.openai.com"
    static let authorize = URL(string: "https://auth.openai.com/api/accounts/authorize")!
    static let token = URL(string: "https://auth.openai.com/api/accounts/oauth/token")!
    static let revoke = URL(string: "https://auth.openai.com/api/accounts/oauth/revoke")!
    static let keys = URL(string: "https://auth.openai.com/.well-known/jwks.json")!
    static let resource = "https://api.openai.com/v1"
    /// só serve para o primeiro registro; o identificador de verdade volta na resposta
    static let newClient = "dynamic_agent_client"
    static let appName = "Disk Lens"
    static let planScope = "chatgpt.tokens.use.direct"
    static let scopes = "openid profile email offline_access resource.invoke \(planScope)"
    static let callbackPath = "/auth/callback"

    /// Uma tentativa de login. Os valores secretos valem uma vez só.
    struct Attempt: Sendable {
        let clientID: String, hostID: String, redirect: String
        let state = OAuth.random(), nonce = OAuth.random(), verifier = OAuth.random()
        var isNew: Bool { clientID == OAuth.newClient }

        func url(idToken: String? = nil, email: String? = nil, asksAgain: Bool = false) -> URL {
            var items = ["client_id": clientID, "ext_agent_host_id": hostID, "response_type": "code", "redirect_uri": redirect, "scope": OAuth.scopes, "resource": OAuth.resource,
                         "state": state, "nonce": nonce, "code_challenge_method": "S256", "code_challenge": OAuth.challenge(verifier)]
            if isNew { items["agent_name_hint"] = OAuth.appName } else { items["id_token_hint"] = idToken; items["login_hint"] = email }
            if asksAgain { items["prompt"] = "consent" }
            return URL(string: OAuth.authorize.absoluteString + "?" + OAuth.form(items))!
        }

        /// Confere a volta do navegador e devolve o código e o identificador do cliente.
        func read(_ query: [String: String]) throws -> (code: String, clientID: String) {
            guard query["state"] == state else { throw ChatGPTError.invalid("a resposta não é deste pedido") }
            if let error = query["error"] { throw error == "access_denied" ? ChatGPTError.declined : ChatGPTError.refused(status: 0, code: error) }
            guard let code = query["code"], !code.isEmpty else { throw ChatGPTError.invalid("faltou o código de autorização") }
            guard isNew else {
                if let returned = query["client_id"], returned != clientID { throw ChatGPTError.invalid("a resposta é de outro registro") }
                return (code, clientID)
            }
            guard let issued = query["client_id"], !issued.isEmpty, issued != OAuth.newClient else { throw ChatGPTError.invalid("o registro do app ficou incompleto") }
            return (code, issued)
        }
    }

    static func random() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess, "sem números aleatórios seguros")
        return Data(bytes).base64URL
    }

    static func challenge(_ verifier: String) -> String { Data(SHA256.hash(data: Data(verifier.utf8))).base64URL }

    /// `application/x-www-form-urlencoded`, em ordem fixa
    static func form(_ items: [String: String]) -> String {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return items.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe)!)" }.joined(separator: "&")
    }

    static func query(_ target: String) -> [String: String] {
        guard let mark = target.firstIndex(of: "?") else { return [:] }
        return Dictionary(target[target.index(after: mark)...].split(separator: "&").compactMap { pair in
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.replacingOccurrences(of: "+", with: " ").removingPercentEncoding }
            guard let name = parts.first ?? nil else { return nil }
            return (name, (parts.count > 1 ? parts[1] : "") ?? "")
        }) { first, _ in first }
    }
}

/// Quem entrou, tirado do ID token depois de conferir a assinatura.
struct Identity: Equatable, Sendable {
    let subject: String, email: String?

    private struct Header: Decodable { let alg: String, kid: String? }
    private struct Keys: Decodable { struct Key: Decodable { let kty: String, kid: String?, n: String?, e: String? }; let keys: [Key] }

    static func verify(_ token: String, keys: Data, clientID: String, nonce: String, now: Date = .now) throws -> Identity {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let head = Data(base64URL: parts[0]), let body = Data(base64URL: parts[1]), let signature = Data(base64URL: parts[2]),
              let header = try? JSONDecoder().decode(Header.self, from: head), let claims = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            throw ChatGPTError.invalid("a identidade veio em formato estranho")
        }
        guard header.alg == "RS256" else { throw ChatGPTError.invalid("a identidade usa uma assinatura não aceita") }
        guard let list = try? JSONDecoder().decode(Keys.self, from: keys).keys,
              let key = list.first(where: { $0.kty == "RSA" && $0.kid == header.kid }), let modulus = key.n.flatMap(Data.init(base64URL:)), let exponent = key.e.flatMap(Data.init(base64URL:)),
              let secKey = SecKeyCreateWithData(rsa(modulus, exponent) as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary, nil),
              SecKeyVerifySignature(secKey, .rsaSignatureMessagePKCS1v15SHA256, Data("\(parts[0]).\(parts[1])".utf8) as CFData, signature as CFData, nil) else {
            throw ChatGPTError.invalid("a assinatura da identidade não confere")
        }
        let audience = claims["aud"] as? [String] ?? (claims["aud"] as? String).map { [$0] } ?? []
        guard claims["iss"] as? String == OAuth.issuer else { throw ChatGPTError.invalid("a identidade não veio da OpenAI") }
        guard audience.contains(clientID) else { throw ChatGPTError.invalid("a identidade é de outro app") }
        guard claims["nonce"] as? String == nonce else { throw ChatGPTError.invalid("a identidade não é deste pedido") }
        guard let expires = claims["exp"] as? Double, expires > now.timeIntervalSince1970 - 60 else { throw ChatGPTError.invalid("a identidade já expirou. Confira o relógio do Mac") }
        guard let subject = claims["sub"] as? String, !subject.isEmpty else { throw ChatGPTError.invalid("faltou dizer quem entrou") }
        return Identity(subject: subject, email: claims["email"] as? String)
    }

    /// chave pública no formato que o macOS lê: SEQUENCE { INTEGER n, INTEGER e }
    private static func rsa(_ modulus: Data, _ exponent: Data) -> Data {
        func block(_ tag: UInt8, _ content: Data) -> Data {
            var size = Data()
            if content.count < 128 { size.append(UInt8(content.count)) } else {
                let bytes = withUnsafeBytes(of: UInt32(content.count).bigEndian) { Data($0).drop { $0 == 0 } }
                size.append(0x80 | UInt8(bytes.count)); size.append(bytes)
            }
            return Data([tag]) + size + content
        }
        func integer(_ value: Data) -> Data {
            let bytes = Data(value.drop { $0 == 0 })
            return block(0x02, (bytes.first ?? 0) >= 0x80 ? Data([0]) + bytes : bytes)
        }
        return block(0x30, integer(modulus) + integer(exponent))
    }
}

extension Data {
    var base64URL: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }

    init?(base64URL text: String) {
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}
