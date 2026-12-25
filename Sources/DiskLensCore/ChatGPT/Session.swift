import Foundation
import Security

/// O login guardado. Ao sair, os tokens somem, mas o registro do app na conta fica para o próximo login.
struct StoredSession: Codable, Equatable, Sendable {
    var hostID: String, clientID: String?, subject: String?, email: String?
    var idToken: String?, accessToken: String?, refreshToken: String?, expires: Date?, scopes: [String] = []

    init(hostID: String, clientID: String? = nil, subject: String? = nil, email: String? = nil) {
        self.hostID = hostID; self.clientID = clientID; self.subject = subject; self.email = email
    }

    var isSignedIn: Bool { refreshToken != nil || accessToken != nil }
    var canUsePlan: Bool { isSignedIn && scopes.contains(OAuth.planScope) }

    mutating func clearTokens() { idToken = nil; accessToken = nil; refreshToken = nil; expires = nil; scopes = [] }
}

/// Onde o login fica guardado. Os testes usam um na memória.
public protocol SecretStore: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
}

/// Chaves do macOS: criptografado, só deste usuário e só neste Mac.
public struct KeychainStore: SecretStore {
    private let service: String
    public init(service: String = "com.gril0.disk-lens.chatgpt") { self.service = service }
    private var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "sessao"] }

    public func load() throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Self.error(status) }
        return result as? Data
    }

    public func save(_ data: Data) throws {
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging([kSecValueData: data, kSecAttrLabel: "Disk Lens: login do ChatGPT", kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Self.error(status) }
    }

    private static func error(_ status: OSStatus) -> ChatGPTError { .storage(SecCopyErrorMessageString(status, nil) as String? ?? "Código \(status)") }
}

/// Rede. Separada para os testes responderem no lugar da OpenAI.
public protocol Network: Sendable {
    func data(_ request: URLRequest) async throws -> (Data, Int)
    /// linhas de uma resposta que chega aos poucos
    func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, Error>, Int)
}

/// Sem cookies, sem cache e sem seguir redirecionamentos, que poderiam levar um token para outro endereço.
public final class WebNetwork: NSObject, Network, URLSessionTaskDelegate, @unchecked Sendable {
    private var session: URLSession!

    public override init() {
        super.init()
        let options = URLSessionConfiguration.ephemeral
        options.httpShouldSetCookies = false; options.httpCookieAcceptPolicy = .never; options.urlCache = nil
        options.timeoutIntervalForRequest = 90; options.waitsForConnectivity = false
        session = URLSession(configuration: options, delegate: self, delegateQueue: nil)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }

    public func data(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch { throw Self.translate(error) }
    }

    public func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, Error>, Int) {
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let stream = AsyncThrowingStream<String, Error> { continuation in
                let task = Task {
                    do { for try await line in bytes.lines { continuation.yield(line) }; continuation.finish() } catch { continuation.finish(throwing: Self.translate(error)) }
                }
                continuation.onTermination = { _ in task.cancel() }
            }
            return (stream, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch { throw Self.translate(error) }
    }

    private static func translate(_ error: Error) -> ChatGPTError {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return .cancelled }
        return .unavailable((error as? URLError)?.code == .notConnectedToInternet ? "Este Mac está sem internet." : "Tente de novo em instantes.")
    }
}
