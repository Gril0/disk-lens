import AppKit
import DiskLensCore
import Observation
import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case overview = "Visão geral", analysis = "Análise", explore = "Explorar", tags = "Tags", review = "Revisar"
    case doubts = "Dúvidas", history = "Histórico", chat = "Conversa", connections = "Conexões"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "chart.pie.fill"
        case .analysis: "magnifyingglass"
        case .explore: "folder.fill"
        case .tags: "tag.fill"
        case .review: "checklist"
        case .doubts: "questionmark"
        case .history: "clock.arrow.circlepath"
        case .chat: "bubble.left.fill"
        case .connections: "link"
        }
    }
    var hue: Hue {
        switch self {
        case .overview: .blue
        case .analysis: .teal
        case .explore: .orange
        case .tags: .magenta
        case .review: .red
        case .doubts: .yellow
        case .history: .azure
        case .chat: .violet
        case .connections: .green
        }
    }
}

/// O que vai acontecer se a pessoa confirmar.
struct ChangePreview: Identifiable, Sendable {
    struct Step: Identifiable, Sendable {
        var id: String { suggestion.id }
        let suggestion: Suggestion, allowed: [ChangeRequest], blocked: [(path: String, reason: String)], warning: String?
        var bytes: Int64 { allowed.reduce(0) { $0 + $1.bytes } }
    }
    let id = UUID()
    let steps: [Step]
    var count: Int { steps.reduce(0) { $0 + $1.allowed.count } }
    var trashBytes: Int64 { steps.filter { $0.suggestion.kind == .trash }.reduce(0) { $0 + $1.bytes } }
}

struct WorkProgress { let title: String; var done: Int, total: Int }

@MainActor @Observable
final class AppModel {
    /// Volume onde ficam os arquivos da pessoa. O do sistema é só leitura e não entra no scan.
    nonisolated static let dataVolume = "/System/Volumes/Data"

    var screen: Screen = .overview
    var place = "Documentos"
    var isOrganizing = false

    private(set) var estimate = VolumeEstimate.read(AppModel.dataVolume)
    private(set) var report: DiskReport?
    private(set) var progress: DiskScanner.Progress?
    private(set) var scannedAt: Date?
    private(set) var tagged: [TaggedItem] = []
    /// cópias que a pessoa muda na tela; nada disso mexe no disco
    var groups: [String: [OrganizeGroup]] = [:]
    var suggestions: [Suggestion] = []
    var doubts: [Doubt] = []
    private(set) var history: [ChangeRecord] = []
    /// o que vai acontecer, à espera do ok da pessoa
    var preview: ChangePreview?
    private(set) var working: WorkProgress?
    /// problema para mostrar em um aviso
    var alert: String?
    private let store: ChangeStore?
    private let home: String

    /// o que pode sair do Mac para a IA; fica guardado entre uma abertura e outra
    var sharesNames: Bool { didSet { UserDefaults.standard.set(!sharesNames, forKey: "iaSemNomes") } }
    var sharesSizes: Bool { didSet { UserDefaults.standard.set(!sharesSizes, forKey: "iaSemTamanhos") } }
    private(set) var access: AccessStatus = .unknown
    var isOnboarded: Bool { didSet { UserDefaults.standard.set(isOnboarded, forKey: "boasVindasFeitas") } }

    let chat: ChatConnection
    let conversation = Conversation()
    private var scanner: DiskScanner?

    /// pasta pessoal que o app analisa e pode mudar; os testes usam uma temporária
    init(home: String = NSHomeDirectory(), storePath: String = NSHomeDirectory() + "/Library/Application Support/Disk Lens/historico.sqlite",
         secrets: SecretStore = KeychainStore(), network: Network = WebNetwork()) {
        self.home = home
        chat = ChatConnection(secrets: secrets, network: network)
        sharesNames = !UserDefaults.standard.bool(forKey: "iaSemNomes")
        sharesSizes = !UserDefaults.standard.bool(forKey: "iaSemTamanhos")
        var problem: String?
        do { store = try ChangeStore(path: storePath) } catch {
            store = nil
            problem = "O histórico não abriu, então o app não vai mudar nada. (\(error))"
        }
        isOnboarded = UserDefaults.standard.bool(forKey: "boasVindasFeitas")
        access = FullDiskAccessChecker().check()
        alert = problem
        loadHistory()
    }

    var isScanning: Bool { progress != nil }
    var places: [Place] { report?.places ?? [] }
    var openDoubts: Int { doubts.filter { $0.answer == nil }.count }
    var usedShare: Double { estimate.map { Double($0.usedBytes) / Double(max(1, $0.totalBytes)) } ?? 0 }
    var cleanupShare: Double { Double(report?.cleanupBytes ?? 0) / Double(max(1, estimate?.usedBytes ?? 1)) }
    var organizedShare: Double { Double(report?.taggedFolders ?? 0) / Double(max(1, report?.totalFolders ?? 1)) }

    func open(_ screen: Screen) { self.screen = screen }

    func windowOpened() {
        refreshAccess()
        if isOnboarded, report == nil { startScan() }
    }

    func refreshAccess() {
        let now = FullDiskAccessChecker().check()
        guard now != access else { return }
        access = now
        // com a permissão nova dá para ver o que faltava
        if now == .granted, isOnboarded { cancelScan(); startScan() }
    }

    func startScan() {
        guard scanner == nil, working == nil else { return }
        let home = home, access = access
        estimate = VolumeEstimate.read(Self.dataVolume)
        guard let estimate else { return }
        let scanner = DiskScanner(root: Self.dataVolume, skipped: ProtectedFolders.toSkip(home: home, access: access), looseFolders: DiskReport.looseFolders(home: home))
        self.scanner = scanner
        progress = DiskScanner.Progress()
        Task {
            async let work: (DiskReport?, [TaggedItem]) = Task.detached(priority: .userInitiated) {
                let scan = scanner.run()
                guard !scan.isCancelled else { return (nil, []) }
                let tagged = FinderTags.read(home: home)
                let tags = Dictionary(tagged.map { ($0.path, $0.tags) }) { first, _ in first }
                return (DiskReport(scan: scan, estimate: estimate, home: home, tags: tags, appName: Self.appName), tagged)
            }.value
            let ticker = Task { while !Task.isCancelled { progress = scanner.progress; try? await Task.sleep(for: .milliseconds(120)) } }
            let (report, tagged) = await work
            ticker.cancel()
            guard self.scanner === scanner else { return }
            self.scanner = nil
            progress = nil
            if let report { show(report, tagged) }
        }
    }

    func cancelScan() {
        scanner?.cancel()
        scanner = nil
        progress = nil
    }

    private func show(_ report: DiskReport, _ tagged: [TaggedItem]) {
        self.report = report
        self.tagged = tagged
        scannedAt = .now
        groups = report.groups
        suggestions = report.suggestions
        let answers = UserDefaults.standard.dictionary(forKey: "respostas") as? [String: [String]] ?? [:]
        doubts = report.doubts.map { doubt in
            var doubt = doubt
            if let saved = answers[doubt.id], saved.count == 2 { doubt.answer = Doubt.Answer(rawValue: saved[0]); doubt.explanation = saved[1] }
            return doubt
        }
        doubts.filter { $0.answer == .trash }.forEach(suggestRemoval)
        if !report.places.contains(where: { $0.name == place }) { place = report.places.first?.name ?? place }
    }

    nonisolated private static func appName(_ identifier: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier).map { $0.deletingPathExtension().lastPathComponent }
    }

    // MARK: dúvidas

    func answer(_ id: String, _ answer: Doubt.Answer?) {
        guard let index = doubts.firstIndex(where: { $0.id == id }) else { return }
        doubts[index].answer = answer
        // a resposta não apaga nada: só leva o item para a mesma revisão de sempre
        suggestions.removeAll { $0.id == id }
        if answer == .trash { suggestRemoval(doubts[index]) }
        let saved = doubts.compactMap { doubt in doubt.answer.map { (doubt.id, [$0.rawValue, doubt.explanation]) } }
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: saved), forKey: "respostas")
    }

    private func suggestRemoval(_ doubt: Doubt) {
        suggestions.append(Suggestion(id: doubt.id, kind: .trash, title: doubt.name, reason: "Você disse que pode ir para a Lixeira", changes: [ChangeRequest(source: doubt.id, bytes: doubt.bytes)]))
    }

    // MARK: IA

    /// Só o que a pessoa deixou sair. Nulo quando não há análise ou nada está liberado.
    var briefing: DiskBriefing? {
        let sharing = Sharing(names: sharesNames, sizes: sharesSizes)
        guard let report, !sharing.sharesNothing else { return nil }
        return DiskBriefing(report, sharing)
    }

    func ask(_ question: String) {
        guard let briefing, chat.status.canUsePlan else { return }
        conversation.send(question, briefing: briefing, chat: chat)
    }

    /// A proposta entra em Revisar, marcada porque a pessoa acabou de escolher. Nada muda até ela aprovar lá.
    func take(_ proposal: DiskBriefing.Proposal) {
        suggestions.removeAll { $0.id == proposal.suggestion.id }
        suggestions.append(proposal.suggestion)
        conversation.markTaken(proposal.id)
        open(.review)
    }

    // MARK: mudanças

    var chosen: [Suggestion] { suggestions.filter { $0.isOn && !isCovered($0) } }
    var shownSuggestions: Int { suggestions.reduce(0) { $0 + (isCovered($1) ? 0 : 1) } }

    /// Uma sugestão pronta que a pessoa já escolheu item a item no modo Organizar não aparece duas vezes.
    func isCovered(_ item: Suggestion) -> Bool {
        guard item.kind == .trash, !item.id.hasPrefix("lixeira-"), !item.id.hasPrefix(DiskBriefing.Proposal.prefix) else { return false }
        let picked = Set(suggestions.filter { $0.id.hasPrefix("lixeira-") }.flatMap(\.paths))
        return !picked.isEmpty && Set(item.paths).isSubset(of: picked)
    }

    func decide(_ place: String, _ id: String, _ decision: Decision) {
        guard let index = groups[place]?.firstIndex(where: { $0.id == id }) else { return }
        groups[place]?[index].decide(decision)
        replaceOrganize(place, isOn: false)
    }

    /// Leva as escolhas do modo Organizar para Revisar, já marcadas.
    func reviewOrganize(_ place: String) {
        replaceOrganize(place, isOn: true)
        open(.review)
    }

    private func replaceOrganize(_ place: String, isOn: Bool) {
        suggestions.removeAll { $0.id == "organizar-\(place)" || $0.id == "lixeira-\(place)" }
        suggestions += Suggestion.organize(place, groups[place] ?? [], isOn: isOn)
    }

    private func executor() -> ChangeExecutor? {
        guard let store else { return nil }
        let apps = NSWorkspace.shared.runningApplications.flatMap { [$0.bundleIdentifier, $0.localizedName] }.compactMap { $0?.lowercased() }
        return ChangeExecutor(safety: SafetyGuard(home: home, runningApps: Set(apps)), store: store)
    }

    /// Confere tudo e mostra o que vai acontecer. Ainda não muda nada.
    func prepareApproval() {
        guard let executor = executor(), working == nil, !chosen.isEmpty else { return }
        var seen = Set<String>()
        // o mesmo arquivo pode estar em duas sugestões: conta uma vez só
        let steps = chosen.map { item in (item, item.changes.filter { seen.insert($0.source).inserted }) }
        let editsVideo = report?.profiles.contains { $0.name == "Edição de vídeo" } ?? false
        Task {
            preview = await Task.detached(priority: .userInitiated) {
                ChangePreview(steps: steps.compactMap { item, changes in
                    guard !changes.isEmpty else { return nil }
                    let checked = changes.map { ($0, executor.safety.problem($0, item.kind)) }
                    return .init(suggestion: item, allowed: checked.filter { $0.1 == nil }.map(\.0), blocked: checked.compactMap { change, problem in problem.map { (change.source, $0) } },
                                 warning: Self.warning(item, changes, editsVideo))
                })
            }.value
        }
    }

    nonisolated private static func warning(_ item: Suggestion, _ changes: [ChangeRequest], _ editsVideo: Bool) -> String? {
        if item.id == "sobras-em-uso" { return "Da próxima vez que abrir estes projetos, vai ser preciso baixar e compilar de novo." }
        if item.kind == .move, editsVideo, changes.contains(where: { [.video, .audio].contains(LooseFileSorter.kind($0.source)) }) {
            return "Projetos de edição podem perder a ligação com vídeos e áudios movidos. Na dúvida, deixe esses de fora."
        }
        return nil
    }

    /// Só é chamada pelo botão da confirmação.
    func confirm(_ preview: ChangePreview) {
        self.preview = nil
        guard let executor = executor(), working == nil else { return }
        cancelScan()
        let steps = preview.steps.filter { !$0.allowed.isEmpty }, total = preview.count
        working = WorkProgress(title: "Fazendo as mudanças", done: 0, total: total)
        Task {
            let failure: String? = await Task.detached(priority: .userInitiated) {
                var finished = 0
                for step in steps {
                    do {
                        try executor.run(step.suggestion.kind, title: step.suggestion.title, author: step.suggestion.id.hasPrefix(DiskBriefing.Proposal.prefix) ? .assistant : .person, step.allowed) { count in
                            let now = finished + count
                            Task { @MainActor in self.advance(to: now) }
                        }
                    } catch { return "Parei antes de \"\(step.suggestion.title)\": o histórico não gravou. (\(error))" }
                    finished += step.allowed.count
                }
                return nil
            }.value
            finish(failure)
        }
    }

    func undo(_ id: String) {
        guard let executor = executor(), working == nil, let record = history.first(where: { $0.id == id }) else { return }
        cancelScan()
        working = WorkProgress(title: "Revertendo", done: 0, total: record.count(.done))
        Task {
            let failure: String? = await Task.detached(priority: .userInitiated) {
                do { try executor.undo(id) { count in Task { @MainActor in self.advance(to: count) } }; return nil } catch { return "Não deu para reverter. (\(error))" }
            }.value
            finish(failure)
        }
    }

    /// os avisos podem chegar fora de ordem, ou depois do fim
    private func advance(to done: Int) {
        guard var work = working, done > work.done else { return }
        work.done = done
        working = work
    }

    private func finish(_ failure: String?) {
        working = nil
        alert = failure
        loadHistory()
        open(.history)
        startScan()
    }

    private func loadHistory() {
        guard let store else { return }
        do { history = try store.records() } catch { alert = "Não consegui ler o histórico. (\(error))" }
    }

    // MARK: Finder e Ajustes

    static func reveal(_ paths: [String]) {
        NSWorkspace.shared.activateFileViewerSelecting(paths.prefix(20).map { URL(fileURLWithPath: $0) })
    }

    static func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}
