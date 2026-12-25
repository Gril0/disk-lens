import AppKit
import DiskLensCore
import Observation

/// Procura versões novas no GitHub, no máximo uma vez por dia. Só instala quando a pessoa clica.
@MainActor @Observable
final class Updates {
    enum State: Equatable { case idle, checking, current, installing(String), failed(String) }

    private(set) var state = State.idle
    private(set) var release: AppRelease?
    var isShowing = false
    var checksAlone: Bool { didSet { defaults.set(checksAlone, forKey: "procuraVersoes") } }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// nil fora do app instalado: aí não há o que atualizar
    private let current = AppVersion(AppInfo.version)
    private var app: URL { Bundle.main.bundleURL }

    init(defaults: UserDefaults) { self.defaults = defaults; checksAlone = defaults.object(forKey: "procuraVersoes") as? Bool ?? true }

    /// Chamada ao abrir o app. O ícone pode ficar semanas aberto, então olha de novo de tempos em tempos.
    func start() {
        guard current != nil, timer == nil else { return }
        timer = Task {
            try? await Task.sleep(for: .seconds(20))
            while !Task.isCancelled {
                let last = defaults.object(forKey: "procurouVersoesEm") as? Date ?? .distantPast
                if checksAlone, Date.now.timeIntervalSince(last) > 23 * 3600 { await check(isAsked: false) }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// `isAsked`: a pessoa pediu, então também conta quando não há nada ou quando deu errado.
    func check(isAsked: Bool) async {
        guard state != .checking, !isInstalling else { return }
        guard let current else { if isAsked { state = .failed("Esta é uma versão de desenvolvimento.") }; return }
        state = .checking
        do {
            // sem cookies nem nada que identifique a pessoa ou o Mac
            var request = URLRequest(url: AppRelease.feed, timeoutInterval: 20)
            request.setValue("Disk-Lens", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            release = try AppRelease.newest(in: data, above: current)
            defaults.set(Date.now, forKey: "procurouVersoesEm")
            state = release == nil ? .current : .idle
        } catch { state = isAsked ? .failed("Não consegui procurar agora. Confira a internet e tente de novo.") : .idle }
    }

    var isInstalling: Bool { if case .installing = state { true } else { false } }

    /// Baixa, confere a assinatura, troca o app e abre de novo. O antigo vai para a Lixeira.
    func install() {
        guard let release, !isInstalling else { return }
        if let problem = AppUpdate.obstacle(app) { state = .failed(problem.text); return }
        state = .installing("Baixando…")
        let app = app
        Task {
            do {
                let (file, response) = try await URLSession(configuration: .ephemeral).download(from: release.file)
                defer { try? FileManager.default.removeItem(at: file) }
                guard (response as? HTTPURLResponse)?.statusCode == 200, try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == release.size else { throw AppUpdate.Problem("O arquivo não chegou inteiro. Tente de novo.") }
                state = .installing("Conferindo e instalando…")
                // o hdiutil reconhece a imagem pelo nome
                let image = file.deletingLastPathComponent().appendingPathComponent("disk-lens-\(UUID().uuidString).dmg")
                try FileManager.default.moveItem(at: file, to: image)
                defer { try? FileManager.default.removeItem(at: image) }
                try await Task.detached(priority: .userInitiated) { try AppUpdate.install(image, over: app, version: release.version) }.value
                AppUpdate.reopen(app, after: ProcessInfo.processInfo.processIdentifier)
                NSApp.terminate(nil)
            } catch { state = .failed((error as? AppUpdate.Problem)?.text ?? "O download não terminou. Tente de novo.") }
        }
    }

    #if DEBUG
    func preview(_ release: AppRelease?) { self.release = release }
    #endif
}
