import DiskLensCore
import Foundation
import Observation

/// Portas de entrada para outras IAs. Todas começam fechadas, e o que chega só vira proposta em Revisar.
@MainActor @Observable
final class Bridge {
    /// plugin do Claude, dentro deste Mac
    private(set) var isClaudeOn: Bool
    private(set) var claudeProblem: String?
    /// última vez que alguém usou uma ferramenta
    private(set) var lastUse: Date?

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let socketPath: String
    @ObservationIgnored private var local: LocalSocket.Server?

    init(defaults: UserDefaults, socketPath: String) {
        self.defaults = defaults; self.socketPath = socketPath
        isClaudeOn = defaults.bool(forKey: "claudeLigado")
    }

    /// Reabre o que a pessoa deixou ligado. Chamada ao abrir o app.
    func start(_ model: AppModel) {
        self.model = model
        if isClaudeOn { openLocal() }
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

    private func desk(_ source: DiskBriefing.Proposal.Source) -> ToolDesk {
        ToolDesk(snapshot: { [weak self] in await self?.snapshot() }, search: { FileSearch.find($0, $1) }, receive: { [weak self] proposals in await self?.model?.receive(proposals, from: source) ?? 0 })
    }

    private func snapshot() async -> ToolDesk.Snapshot? {
        lastUse = .now
        guard let model, let report = await model.readyReport() else { return nil }
        return .init(report: report, sharing: model.sharing, preferences: model.tagPreferences, date: model.scannedAt ?? .now)
    }
}
