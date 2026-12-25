import DiskLensCore
import Foundation
import Observation

/// Portas de entrada para outras IAs. Todas começam fechadas, e o que chega só vira proposta em Revisar.
@MainActor @Observable
final class Bridge {
    /// plugin do Claude, dentro deste Mac
    private(set) var isClaudeOn: Bool
    private(set) var claudeProblem: String?
    /// ai-center, pela rede
    private(set) var isNetworkOn: Bool
    private(set) var networkProblem: String?
    /// o único endereço que consegue conectar
    private(set) var allowedAddress: String
    private(set) var token: String?
    private(set) var port: UInt16
    /// última vez que alguém usou uma ferramenta
    private(set) var lastUse: Date?

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let socketPath: String
    @ObservationIgnored private var local: LocalSocket.Server?
    @ObservationIgnored private var network: NetworkServer?
    @ObservationIgnored private let tokens: SecretStore
    /// separa os avisos da conexão atual dos de uma que já foi fechada
    @ObservationIgnored private var round = 0
    nonisolated static let defaultPort: UInt16 = 8717

    init(defaults: UserDefaults, socketPath: String, tokens: SecretStore, port: UInt16) {
        self.defaults = defaults; self.socketPath = socketPath; self.tokens = tokens; self.port = port
        isNetworkOn = defaults.bool(forKey: "redeLigada")
        allowedAddress = defaults.string(forKey: "redeEndereco") ?? ""
        isClaudeOn = defaults.bool(forKey: "claudeLigado")
    }

    /// Reabre o que a pessoa deixou ligado. Chamada ao abrir o app.
    func start(_ model: AppModel) {
        self.model = model
        if isClaudeOn { openLocal() }
        if isNetworkOn { if let peer = PeerAddress(allowedAddress) { openNetwork(peer) } else { closeNetwork() } }
    }

    func setClaude(_ on: Bool) {
        isClaudeOn = on
        defaults.set(on, forKey: "claudeLigado")
        if on { openLocal() } else { local?.stop(); local = nil; claudeProblem = nil }
    }

    private func openLocal() {
        let desk = desk(.claude)
        do {
            local?.stop()
            local = try LocalSocket.Server(socketPath) { await desk.call($0, $1) }
            claudeProblem = nil
        } catch { local = nil; claudeProblem = "A ponte não abriu. \((error as? LocalSocket.Problem)?.text ?? "")" }
    }

    // MARK: rede

    func openNetwork(_ peer: PeerAddress) {
        do {
            if token == nil { token = try tokens.load().map { String(decoding: $0, as: UTF8.self) } }
            if token == nil { let new = NetworkServer.newToken(); try tokens.save(Data(new.utf8)); token = new }
        } catch { networkProblem = "Não consegui guardar o token nas Chaves. A rede continua fechada."; return }
        allowedAddress = peer.text
        defaults.set(peer.text, forKey: "redeEndereco")
        defaults.set(true, forKey: "redeLigada")
        isNetworkOn = true
        listen(peer)
    }

    func closeNetwork() {
        round += 1
        network?.stop(); network = nil
        isNetworkOn = false
        networkProblem = nil
        defaults.set(false, forKey: "redeLigada")
    }

    /// O antigo para de valer na hora.
    func renewToken() {
        let new = NetworkServer.newToken()
        do { try tokens.save(Data(new.utf8)) } catch { networkProblem = "Não consegui guardar o token novo. O antigo continua valendo."; return }
        token = new
        if isNetworkOn, let peer = PeerAddress(allowedAddress) { listen(peer) }
    }

    private func listen(_ peer: PeerAddress) {
        guard let token else { return }
        let desk = desk(.network)
        round += 1
        let current = round
        let old = network
        network = nil
        networkProblem = nil
        Task {
            await old?.stopAndWait()
            guard round == current else { return } // a pessoa desligou ou trocou de novo nesse meio tempo
            do {
                network = try NetworkServer(port: port, allowed: peer, token: token, version: AppInfo.version, call: { await desk.call($0, $1) }) { state in
                    Task { @MainActor [weak self] in
                        guard let self, round == current else { return }
                        switch state {
                        case let .ready(port): self.port = port; networkProblem = nil
                        case let .failed(text): networkProblem = text
                        }
                    }
                }
            } catch { networkProblem = "A rede não abriu. (\(error.localizedDescription))" }
        }
    }

    /// Como o outro computador chama este Mac.
    var urls: [String] { Self.addresses().map { "http://\($0):\(port)/mcp" } }

    /// Os endereços deste Mac em redes particulares.
    private static func addresses() -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?, list: [String] = []
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        for item in sequence(first: first, next: { $0?.pointee.ifa_next }).compactMap(\.self) {
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET), item.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0, item.pointee.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: name)
            if PeerAddress(text) != nil, !text.hasPrefix("169.254."), !list.contains(text) { list.append(text) }
        }
        return Array(list.prefix(3))
    }

    private func desk(_ source: DiskBriefing.Proposal.Source) -> ToolDesk {
        ToolDesk(snapshot: { [weak self] in await self?.snapshot() }, search: { FileSearch.find($0, $1) }, receive: { [weak self] proposals in await self?.model?.receive(proposals, from: source) ?? 0 })
    }

    private func snapshot() async -> ToolDesk.Snapshot? {
        lastUse = .now
        guard let model, let report = await model.readyReport() else { return nil }
        return .init(report: report, sharing: model.sharing, preferences: model.tagPreferences, date: model.scannedAt ?? .now)
    }
}
