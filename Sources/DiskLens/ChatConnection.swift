import AppKit
import DiskLensCore
import Observation

/// O que a tela mostra da conexão com o ChatGPT.
@MainActor @Observable
final class ChatConnection {
    enum Activity { case idle, signingIn, working }

    private(set) var status = ChatGPT.Status()
    private(set) var activity = Activity.idle
    private(set) var models: [ChatGPT.Model] = []
    /// aviso para a pessoa; erro ou confirmação
    private(set) var message: (text: String, isError: Bool)?
    var showsPlanNotice = false
    var modelID: String? { didSet { UserDefaults.standard.set(modelID, forKey: "modeloChatGPT") } }

    @ObservationIgnored private let client: ChatGPT
    @ObservationIgnored private var signIn: Task<Void, Never>?
    @ObservationIgnored private var isLoaded = false

    init(secrets: SecretStore, network: Network = WebNetwork()) {
        client = ChatGPT(store: secrets, network: network) { url in Task { @MainActor in NSWorkspace.shared.open(url) } }
        modelID = UserDefaults.standard.string(forKey: "modeloChatGPT")
    }

    /// Só olha as Chaves quando a tela precisa.
    func load() async {
        guard !isLoaded else { return }
        isLoaded = true
        do { status = try await client.status() } catch { fail(error) }
        if status.canUsePlan { await loadModels() }
    }

    func startSignIn(asksAgain: Bool = false) {
        guard activity == .idle else { return }
        activity = .signingIn
        message = nil
        signIn = Task {
            do {
                status = try await client.signIn(asksAgain: asksAgain)
                activity = .idle
                NSApp.activate()
                if status.canUsePlan {
                    // a OpenAI pede este aviso só na primeira vez
                    if !UserDefaults.standard.bool(forKey: "avisoPlanoChatGPT") { showsPlanNotice = true; UserDefaults.standard.set(true, forKey: "avisoPlanoChatGPT") }
                    await loadModels()
                }
            } catch {
                activity = .idle
                fail(error)
            }
        }
    }

    func cancelSignIn() { signIn?.cancel() }

    func signOut(forgetting: Bool = false) {
        run {
            let confirmed = forgetting ? try await self.client.forget() : try await self.client.signOut()
            self.models = []
            self.message = confirmed ? ("Você saiu. O login foi apagado deste Mac.", false)
                : ("O login foi apagado deste Mac, mas a OpenAI não confirmou. Para garantir, desconecte o Disk Lens nos ajustes do ChatGPT.", true)
        }
    }

    /// Um pedido curto, para ver se o plano funciona aqui. Não envia nada do disco.
    func test() {
        run {
            if self.models.isEmpty { self.models = try await self.client.models() }
            guard let model = self.model else { throw ChatGPTError.notEligible }
            let answer = try await self.client.reply(model: model.id, instructions: "Responda em português do Brasil, em uma frase curta.", [.init(.user, "Diga que a conexão com o Disk Lens está funcionando.")])
            self.message = ("\(model.name) respondeu: \(answer.prefix(200))", false)
        }
    }

    var model: ChatGPT.Model? { models.first { $0.id == modelID } ?? models.first }

    /// Pedaços da resposta, na ordem em que chegam.
    func reply(_ instructions: String, _ messages: [ChatGPT.Message]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    if models.isEmpty { models = try await client.models() }
                    guard let model else { throw ChatGPTError.notEligible }
                    _ = try await client.reply(model: model.id, instructions: instructions, messages) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    if error as? ChatGPTError == .signedOut { status = ChatGPT.Status(); models = [] }
                    continuation.finish(throwing: Task.isCancelled ? ChatGPTError.cancelled : error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func loadModels() async {
        do { models = try await client.models() } catch { fail(error) }
    }

    private func run(_ body: @escaping @MainActor () async throws -> Void) {
        guard activity == .idle else { return }
        activity = .working
        message = nil
        Task {
            do { try await body() } catch { fail(error) }
            if let now = try? await client.status() { status = now }
            activity = .idle
        }
    }

    private func fail(_ error: Error) {
        let problem = error as? ChatGPTError
        message = (problem?.text ?? "Algo deu errado. Tente de novo.", problem != .cancelled)
        if problem == .signedOut { status = ChatGPT.Status(); models = [] }
    }

    #if DEBUG
    func preview(email: String?) {
        isLoaded = true
        status = ChatGPT.Status(); status.email = email; status.isSignedIn = email != nil; status.canUsePlan = email != nil
        models = email == nil ? [] : [ChatGPT.Model(id: "exemplo", name: "Modelo de exemplo")]
    }
    #endif
}
