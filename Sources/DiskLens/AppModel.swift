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

/// Uma regra à espera do ok da pessoa.
struct RuleDraft: Identifiable { var id: String { place }; let place: String, kinds: Set<LooseFileSorter.Kind> }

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
    @ObservationIgnored private var isCheckingTags = false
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

    /// regras aprovadas pela pessoa, como estão gravadas
    private(set) var rules = AutoRules()
    var ruleDraft: RuleDraft?
    /// por que uma regra não está funcionando
    private(set) var ruleProblem: String?
    /// arquivos que a regra não move ainda porque parecem estar em uso
    private(set) var filesInUse: [String] = []
    @ObservationIgnored var notify: (RuleNotice) -> Void = { Notices.shared.post($0) }
    @ObservationIgnored private var organizer: AutoOrganizer?
    @ObservationIgnored private var watchers: [String: FolderWatcher] = [:]
    @ObservationIgnored private var ruleTimer: Task<Void, Never>?
    @ObservationIgnored private var isCheckingRules = false
    @ObservationIgnored private var mustCheckAgain = false
    @ObservationIgnored private let settle: TimeInterval
    /// pastas fora da análise; só os testes usam, para não ler o disco inteiro a cada passo
    @ObservationIgnored private let ignoring: Set<String>

    /// o que pode sair do Mac para a IA; fica guardado entre uma abertura e outra
    var sharesNames: Bool { didSet { UserDefaults.standard.set(!sharesNames, forKey: "iaSemNomes") } }
    var sharesSizes: Bool { didSet { UserDefaults.standard.set(!sharesSizes, forKey: "iaSemTamanhos") } }
    /// lugares que nenhuma IA vê
    var hiddenPlaces: Set<String> { didSet { defaults.set(hiddenPlaces.sorted(), forKey: "iaSemLugares") } }
    /// pedir sugestões à IA depois da análise; começa desligado
    var suggestsAlone: Bool { didSet { defaults.set(suggestsAlone, forKey: "iaSozinha"); if suggestsAlone { suggestAlone(isAsked: true) } else { aloneTask?.cancel() } } }
    /// como foi a última vez
    private(set) var aloneStatus = ""
    @ObservationIgnored private var aloneTask: Task<Void, Never>?
    private(set) var deepProgress: DeepAnalyzer.Progress?
    private(set) var deepResult: DeepAnalyzer.Result?
    @ObservationIgnored private var deep: DeepAnalyzer?
    private(set) var access: AccessStatus = .unknown
    var isOnboarded: Bool { didSet { UserDefaults.standard.set(isOnboarded, forKey: "boasVindasFeitas") } }

    /// nomes de tag que a pessoa prefere; ficam só neste Mac
    private(set) var tagPreferences: TagPreferences { didSet { defaults.set(try? JSONEncoder().encode(tagPreferences), forKey: "nomesDeTags") } }
    private let defaults: UserDefaults
    let chat: ChatConnection
    let conversation = Conversation()
    let bridge: Bridge
    let updates: Updates
    private var scanner: DiskScanner?

    /// pasta pessoal que o app analisa e pode mudar; os testes usam uma temporária
    init(home: String = NSHomeDirectory(), storePath: String = NSHomeDirectory() + "/Library/Application Support/Disk Lens/historico.sqlite",
         secrets: SecretStore = KeychainStore(), network: Network = WebNetwork(), defaults: UserDefaults = .standard, settle: TimeInterval = 60, ignoring: Set<String> = [], socketPath: String = LocalSocket.defaultPath, tokens: SecretStore = KeychainStore(service: "com.gril0.disk-lens.rede"), port: UInt16 = Bridge.defaultPort) {
        self.home = home
        self.settle = settle
        self.ignoring = ignoring
        updates = Updates(defaults: defaults)
        bridge = Bridge(defaults: defaults, socketPath: socketPath, tokens: tokens, port: port)
        hiddenPlaces = Set(defaults.stringArray(forKey: "iaSemLugares") ?? [])
        suggestsAlone = defaults.bool(forKey: "iaSozinha")
        self.defaults = defaults
        tagPreferences = defaults.data(forKey: "nomesDeTags").flatMap { try? JSONDecoder().decode(TagPreferences.self, from: $0) } ?? TagPreferences()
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
        organizer = store.map { AutoOrganizer(store: $0, settle: settle) { AutoOrganizer.isBusy($0, hasEditor: Editors.isRunning) } }
    }

    var isScanning: Bool { progress != nil }
    /// algo que não pode ser interrompido por uma atualização
    var isBusy: Bool { working != nil || preview != nil || deepProgress != nil || isCheckingRules }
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

    /// A análise pronta, para quem pede de fora do app. Se ainda não houve nenhuma, faz uma: é só leitura.
    func readyReport() async -> DiskReport? {
        guard isOnboarded || !ignoring.isEmpty else { return nil }
        if report == nil, !isScanning { startScan() }
        let limit = Date.now.addingTimeInterval(60)
        while report == nil, isScanning, .now < limit { try? await Task.sleep(for: .milliseconds(200)) }
        return report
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
        let scanner = DiskScanner(root: Self.dataVolume, skipped: ProtectedFolders.toSkip(home: home, access: access).union(ignoring), looseFolders: DiskReport.looseFolders(home: home))
        self.scanner = scanner
        progress = DiskScanner.Progress()
        let known = placesFromHistory, preferences = tagPreferences
        Task {
            async let work: (DiskReport?, [TaggedItem]) = Task.detached(priority: .userInitiated) {
                let scan = scanner.run()
                guard !scan.isCancelled else { return (nil, []) }
                return Self.build(scan, estimate, home, known, preferences)
            }.value
            let ticker = Task { while !Task.isCancelled { progress = scanner.progress; try? await Task.sleep(for: .milliseconds(120)) } }
            let (report, tagged) = await work
            ticker.cancel()
            guard self.scanner === scanner else { return }
            self.scanner = nil
            progress = nil
            if let report { show(report, tagged); suggestAlone() }
        }
    }

    nonisolated private static func build(_ scan: ScanResult, _ estimate: VolumeEstimate, _ home: String, _ known: [String], _ preferences: TagPreferences) -> (DiskReport, [TaggedItem]) {
        let tagged = FinderTags.all(home: home, candidates: DiskReport.tagCandidates(scan, home: home) + known)
        let tags = Dictionary(tagged.map { ($0.path, $0.tags) }) { first, _ in first }
        return (DiskReport(scan: scan, estimate: estimate, home: home, tags: tags, preferences: preferences, lastUse: FinderTags.lastUse, appName: Self.appName), tagged)
    }

    #if DEBUG
    /// só para as imagens do README
    func showDemo(_ report: DiskReport, _ tagged: [TaggedItem]) {
        self.report = report; self.tagged = tagged
        estimate = report.estimate; groups = report.groups; suggestions = report.suggestions; doubts = report.doubts
        access = .granted
    }
    #endif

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
        // o que veio da IA ou da análise profunda não se perde: sai só quando a pessoa aprova, dispensa ou o item some
        suggestions = report.suggestions + suggestions.filter(\.isExtra)
        Task { await forgetMissing() }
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

    // MARK: tags

    /// tags em uso, das mais usadas para as menos, e depois os assuntos sugeridos
    var tagNames: [String] {
        var seen = Set<String>()
        let used = Dictionary(grouping: tagged.flatMap(\.tags)) { $0 }.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map(\.key)
        return (used + tagPreferences.names + TagAdvisor.subjects.map(tagPreferences.name(for:))).filter { seen.insert($0.lowercased()).inserted }
    }

    func canTag(_ path: String) -> Bool { path.hasPrefix(home + "/") && !path.hasPrefix(home + "/Library/") && !path.hasSuffix("/") }

    /// A pessoa escolheu a tag de um item: o clique é a aprovação. Passa pelas mesmas travas e vai para o histórico.
    func addTag(_ text: String, to path: String) async {
        guard let tag = FinderTag.name(text) else { alert = "Este nome não serve para uma tag. Use até 40 letras."; return }
        guard let executor = executor(), working == nil, !isScanning else { alert = "Espere a análise terminar para criar a tag."; return }
        let result = await Task.detached { Result { try executor.run(.tag, title: "Tag \(tag)", [ChangeRequest(source: path, tag: tag)]) } }.value
        switch result {
        case let .success(record):
            if record.canUndo { tagPreferences.rename([], to: tag, topic: nil, always: false) } // aprende o nome
            if let note = record.items.first(where: { $0.status == .skipped })?.note { alert = "A tag não foi criada: \(note.prefix(1).lowercased() + note.dropFirst())." }
        case let .failure(error): alert = "A tag não foi criada: o histórico não gravou. (\(error))"
        }
        loadHistory()
        await reloadTags()
    }

    /// Troca o nome de uma tag sugerida, antes de ela existir, e guarda a preferência.
    func renameTag(_ item: Suggestion, to name: String, own: [String: String], always: Bool) {
        let names = Dictionary(item.paths.map { ($0, own[$0] ?? name) }) { first, _ in first }
        let common = item.paths.filter { own[$0] == nil }
        tagPreferences.rename(common, to: name, topic: item.topic, always: always)
        for (path, name) in own { tagPreferences.rename([path], to: name, topic: nil, always: false) }
        let isMine = item.isExtra
        if isMine, let index = suggestions.firstIndex(where: { $0.id == item.id }) { suggestions.replaceSubrange(index...index, with: item.renamingTags(names)) }
        guard let report else { return }
        // as outras sugestões também podem mudar com o nome novo
        let chosen = Set(suggestions.filter { $0.id.hasPrefix("tag-") }.flatMap(\.selected).map(\.source))
        let first = suggestions.firstIndex { $0.id.hasPrefix("tag-") } ?? suggestions.count
        suggestions.removeAll { $0.id.hasPrefix("tag-") }
        suggestions.insert(contentsOf: report.tagSuggestions(tagPreferences).map { var item = $0; item.pickOnly(chosen); return item }, at: min(first, suggestions.count))
        forget(Self.missing(Set(suggestions.filter { $0.id.hasPrefix("tag-") }.flatMap(\.paths))))
    }

    /// Para onde o app levou ou onde colocou tag: aparece na tela de Tags antes de o Spotlight notar.
    private var placesFromHistory: [String] { history.filter { $0.kind != .trash }.flatMap(\.items).filter { $0.status == .done }.compactMap(\.result) }

    /// Vê o que mudou fora do app, no Finder por exemplo: tags novas e itens que saíram do lugar. Só refaz as telas quando mudou.
    func refreshFromFinder() async {
        guard let scan = report?.scan, !isScanning, working == nil, preview == nil, !isCheckingTags else { return }
        isCheckingTags = true
        defer { isCheckingTags = false }
        let home = home, known = placesFromHistory
        let items = await Task.detached(priority: .utility) { FinderTags.all(home: home, candidates: DiskReport.tagCandidates(scan, home: home) + known) }.value
        func byPath(_ list: [TaggedItem]) -> [String: [String]] { Dictionary(list.map { ($0.path, $0.tags) }) { first, _ in first } }
        guard !isScanning, working == nil, preview == nil else { return }
        if byPath(items) != byPath(tagged) { await reloadTags() }
        await forgetMissing()
    }

    /// Tira de Revisar e de Organizar o que não está mais no lugar da última análise.
    private func forgetMissing() async {
        let paths = Set(suggestions.flatMap(\.paths) + groups.values.joined().flatMap(\.files).map(\.source))
        forget(await Task.detached(priority: .userInitiated) { Self.missing(paths) }.value)
        // tag da IA que o item já recebeu
        for item in suggestions where item.isExtra && item.kind == .tag {
            let done = Set(item.changes.filter { change in tagged.contains { $0.path == change.source && $0.tags.contains { $0.lowercased() == change.tag?.lowercased() } } }.map(\.source))
            if !done.isEmpty, let index = suggestions.firstIndex(where: { $0.id == item.id }) {
                if let left = item.without(done) { suggestions[index] = left } else { suggestions.remove(at: index) }
            }
        }
    }

    nonisolated private static func missing(_ paths: Set<String>) -> Set<String> {
        paths.filter { path in var info = stat(); return lstat(path, &info) != 0 && errno == ENOENT }
    }

    /// Refaz o relatório com as tags novas, sem percorrer o disco de novo e sem perder o que a pessoa já marcou.
    private func reloadTags() async {
        guard let before = report else { return }
        let home = home, known = placesFromHistory, preferences = tagPreferences
        let (fresh, items) = await Task.detached(priority: .userInitiated) { Self.build(before.scan, before.estimate, home, known, preferences) }.value
        guard !isScanning else { return }
        let chosen = Dictionary(suggestions.map { ($0.id, Set($0.selected.map(\.source))) }) { first, _ in first }, ready = Set(before.suggestions.map(\.id))
        // o que veio de Organizar, da IA ou das dúvidas continua como a pessoa deixou
        let mine = suggestions.filter { $0.id.hasPrefix("organizar-") || !ready.contains($0.id) }
        suggestions = fresh.suggestions.filter { !$0.id.hasPrefix("organizar-") }.map { var item = $0; item.pickOnly(chosen[item.id] ?? []); return item } + mine
        report = fresh
        tagged = items
        await forgetMissing()
    }

    // MARK: IA

    var sharing: Sharing { Sharing(names: sharesNames, sizes: sharesSizes, hiddenPlaces: hiddenPlaces) }

    /// Só o que a pessoa deixou sair. Nulo quando não há análise ou nada está liberado.
    var briefing: DiskBriefing? {
        let sharing = sharing
        guard let report, !sharing.sharesNothing else { return nil }
        return DiskBriefing(report, sharing, preferences: tagPreferences)
    }

    func ask(_ question: String) {
        guard let briefing, chat.status.canUsePlan else { return }
        conversation.send(question, briefing: briefing, chat: chat)
    }

    /// A proposta entra em Revisar, marcada porque a pessoa acabou de escolher. Nada muda até ela aprovar lá.
    func take(_ proposal: DiskBriefing.Proposal) {
        let item = proposal.suggestion()
        suggestions.removeAll { $0.id == item.id }
        suggestions.append(item)
        conversation.markTaken(proposal.id)
        open(.review)
    }

    /// Tira de Revisar uma proposta que a pessoa não quer. Nada muda no disco.
    func dismiss(_ id: String) { suggestions.removeAll { $0.id == id && $0.isExtra } }

    /// Propostas que chegaram sem a pessoa pedir: entram desmarcadas e sem repetir o que já está lá. Devolve quantas entraram.
    @discardableResult
    func receive(_ proposals: [DiskBriefing.Proposal], from source: DiskBriefing.Proposal.Source) -> Int {
        // as automáticas de ontem dão lugar às de hoje, menos as que a pessoa já marcou
        if source == .automatic { suggestions.removeAll { $0.id.hasPrefix(DiskBriefing.Proposal.automaticPrefix) && !$0.isOn } }
        var count = 0
        for proposal in proposals where suggestions.filter(\.isExtra).count < 30 {
            guard let item = proposal.without(suggestions)?.suggestion(source) else { continue }
            suggestions.append(item)
            count += 1
        }
        return count
    }

    /// Pede sugestões depois da análise, no máximo uma vez por dia. `isAsked`: a pessoa acabou de ligar.
    private func suggestAlone(isAsked: Bool = false) {
        let last = defaults.object(forKey: "iaSozinhaData") as? Date ?? .distantPast
        guard suggestsAlone, aloneTask == nil, report != nil, isAsked || Date.now.timeIntervalSince(last) > 20 * 3600 else { return }
        aloneTask = Task {
            defer { aloneTask = nil }
            await chat.load()
            guard chat.status.canUsePlan else { aloneStatus = "Conecte o ChatGPT para receber sugestões."; return }
            guard let briefing else { aloneStatus = "Libere nomes ou tamanhos em \"O que a IA vê\"."; return }
            aloneStatus = "Pedindo sugestões…"
            defaults.set(Date.now, forKey: "iaSozinhaData") // conta também a tentativa que falhou, para não insistir
            do {
                var raw = ""
                for try await piece in chat.reply(DiskBriefing.instructions, [.init(.user, "Resumo do disco, só dados:\n\(briefing.text)"), .init(.user, DiskBriefing.automaticRequest)]) { raw += piece }
                guard suggestsAlone, !Task.isCancelled else { aloneStatus = ""; return }
                let count = receive(briefing.read(raw).proposals, from: .automatic), time = Date.now.formatted(.dateTime.hour().minute().locale(Locale(identifier: "pt_BR")))
                aloneStatus = count == 0 ? "Hoje às \(time): nada novo a sugerir." : "Hoje às \(time): \(ByteText.count(count, "sugestão nova", "sugestões novas")) em Revisar."
            } catch { aloneStatus = (error as? ChatGPTError) == .cancelled ? "" : "Não deu para pedir sugestões. \((error as? ChatGPTError)?.text ?? "Tento de novo amanhã.")" }
        }
    }

    // MARK: mudanças

    var chosen: [Suggestion] { suggestions.filter { $0.isOn && !isCovered($0) } }
    var shownSuggestions: Int { suggestions.reduce(0) { $0 + (isCovered($1) ? 0 : 1) } }

    /// Uma sugestão pronta que a pessoa já escolheu item a item no modo Organizar não aparece duas vezes.
    func isCovered(_ item: Suggestion) -> Bool {
        guard item.kind == .trash, !item.id.hasPrefix("lixeira-"), !item.isExtra else { return false }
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
        let old = suggestions.first { $0.id == "organizar-\(place)" }
        suggestions.removeAll { $0.id == "organizar-\(place)" || $0.id == "lixeira-\(place)" }
        suggestions += Suggestion.organize(place, groups[place] ?? [], isOn: isOn).map { item in
            var item = item
            if let old, old.id == item.id { item.keepDestinations(of: old) }
            return item
        }
    }

    // MARK: escolher itens e destino

    /// Troca o destino em uma sugestão de mover. Nada muda no disco.
    func send(_ id: String, _ paths: Set<String>, to destination: Destination) {
        guard let index = suggestions.firstIndex(where: { $0.id == id }) else { return }
        // "escola" e "Escola" são a mesma pasta no Mac: vale o nome que já existe
        let name = folderNames(destination.place).first { $0.compare(destination.folder, options: .caseInsensitive) == .orderedSame } ?? destination.folder
        guard let destination = Destination(place: destination.place, folder: name) else { return }
        suggestions[index].send(paths, to: destination.path(in: home))
    }

    func destination(_ change: ChangeRequest) -> Destination? { change.folder.flatMap { Destination(path: $0, home: home) } }

    /// Pastas da pessoa em um lugar, e as que já foram escolhidas ou sugeridas para ele.
    func folderNames(_ place: String) -> [String] {
        let existing = places.first { $0.name == place }?.folders.filter { $0.movable && !$0.id.hasSuffix("/") }.map(\.name) ?? []
        let planned = suggestions.filter { $0.kind == .move }.flatMap(\.changes).compactMap(destination).filter { $0.place == place }.map(\.folder)
        var seen = Set<String>()
        return (existing + Set(planned).sorted()).filter { seen.insert($0.lowercased()).inserted && Destination.folderName($0) != nil }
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
        // tags primeiro, com os itens ainda no lugar de origem; elas vão junto quando o arquivo muda de pasta
        let order: [ChangeKind] = [.tag, .move, .trash]
        let steps = order.flatMap { kind in chosen.filter { $0.kind == kind } }.map { item in
            (item, item.selected.filter { seen.insert(($0.tag.map { "\($0)|" } ?? "") + $0.source).inserted })
        }
        // uma cópia só sai se a que fica não estiver saindo na mesma aprovação
        let leaving = Set(steps.filter { $0.0.kind == .trash }.flatMap(\.1).map(\.source))
        let editsVideo = editsVideo
        Task {
            preview = await Task.detached(priority: .userInitiated) {
                ChangePreview(steps: steps.compactMap { item, changes in
                    guard !changes.isEmpty else { return nil }
                    let checked = changes.map { change in (change, change.twin.map { leaving.contains($0.path) } == true ? "A outra cópia também está marcada para sair" : executor.safety.problem(change, item.kind)) }
                    return .init(suggestion: item, allowed: checked.filter { $0.1 == nil }.map(\.0), blocked: checked.compactMap { change, problem in problem.map { (change.source, $0) } },
                                 warning: Self.warning(item, changes, editsVideo))
                })
            }.value
        }
    }

    nonisolated private static func warning(_ item: Suggestion, _ changes: [ChangeRequest], _ editsVideo: Bool) -> String? {
        if item.isPersonal {
            let videos = editsVideo && changes.contains { [.video, .audio].contains(LooseFileSorter.kind($0.source)) }
            return "São arquivos seus, que não dá para gerar de novo.\(videos ? " Vídeos e áudios podem ser de um projeto de edição." : "") Confira cada um."
        }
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

    // MARK: análise profunda

    /// Lê só as pastas escolhidas. O que achar entra em Revisar, desmarcado.
    func startDeep(_ options: DeepAnalyzer.Options) {
        guard deep == nil, !options.isEmpty else { return }
        let analyzer = DeepAnalyzer(options, home: home, preferences: tagPreferences)
        deep = analyzer
        deepResult = nil
        deepProgress = analyzer.progress
        Task {
            let ticker = Task { while !Task.isCancelled { deepProgress = analyzer.progress; try? await Task.sleep(for: .milliseconds(150)) } }
            let result = await Task.detached(priority: .utility) { analyzer.run() }.value
            ticker.cancel()
            deep = nil
            deepProgress = nil
            guard !result.isCancelled else { return }
            deepResult = result
            suggestions.removeAll { $0.id.hasPrefix("extra-") }
            let known = Set(suggestions.filter { $0.kind == .tag }.flatMap(\.changes).map { "\($0.source)|\($0.tag?.lowercased() ?? "")" })
            suggestions += result.suggestions { FinderTag.read($0) }.compactMap { item in
                item.kind == .tag ? item.without(Set(item.changes.filter { known.contains("\($0.source)|\($0.tag?.lowercased() ?? "")") }.map(\.source))) : item
            }
        }
    }

    func cancelDeep() { deep?.cancel() }

    // MARK: regras automáticas

    var editsVideo: Bool { report?.profiles.contains { $0.name == "Edição de vídeo" } ?? false }

    /// Lê as regras gravadas e começa a vigiar. Chamada ao abrir o app, mesmo sem janela.
    func startRules() {
        changeRules { _ in }
        if !rules.list.isEmpty { Notices.shared.askPermission() }
    }

    /// Abre a aprovação. Nada é ligado aqui.
    func askRule(_ place: String) {
        guard AutoRule.folders[place] != nil else { return }
        // o que a pessoa marcou como Deixar ou Lixeira vem desligado
        let left = Set((groups[place] ?? []).filter { $0.decision != .move }.compactMap { LooseFileSorter.Kind(rawValue: $0.name) })
        ruleDraft = RuleDraft(place: place, kinds: rules[place]?.kinds ?? Set(AutoRule.kinds).subtracting(left))
    }

    /// Só é chamada pelo botão da aprovação.
    func approveRule(_ place: String, _ kinds: Set<LooseFileSorter.Kind>) {
        ruleDraft = nil
        guard let rule = AutoRule(place: place, kinds: kinds) else { return }
        changeRules { try $0.approve(rule) }
        Notices.shared.askPermission()
    }

    func turnOffRule(_ place: String) { changeRules { try $0.turnOff(place) } }
    func pauseRules(_ isPaused: Bool) { changeRules { try $0.setPaused(isPaused) } }

    /// quantos arquivos a regra deste lugar moveu hoje e continuam no lugar novo
    func movedToday(_ place: String) -> Int {
        let folder = AutoRule.folders[place].map { "\(home)/\($0)/" } ?? "-"
        return history.filter { $0.author == .rule && Calendar.current.isDateInToday($0.date) }.flatMap(\.items).filter { $0.status == .done && $0.source.hasPrefix(folder) }.count
    }

    private func changeRules(_ change: (ChangeStore) throws -> Void) {
        guard let store else { return }
        do { try change(store); rules = try store.rules() } catch { alert = "As regras automáticas não foram gravadas. (\(error))" }
        watchFolders()
        checkRules()
    }

    private func watchFolders() {
        let active = rules.active
        watchers = watchers.filter { place, _ in active.contains { $0.place == place } }
        for rule in active where watchers[rule.place] == nil {
            let place = rule.place
            watchers[place] = FolderWatcher(rule.folder(in: home)) { gone in
                Task { @MainActor [weak self] in
                    if gone { self?.watchers[place] = nil } // a próxima conferência vigia a pasta nova
                    self?.checkRules()
                }
            }
        }
    }

    /// Olha os lugares com regra. `wait` cresce enquanto um arquivo não termina de chegar.
    private func checkRules(wait: TimeInterval? = nil) {
        ruleTimer?.cancel()
        ruleTimer = nil
        guard !rules.active.isEmpty else { ruleProblem = nil; filesInUse = []; return }
        guard !isCheckingRules else { mustCheckAgain = true; return }
        // durante uma mudança ou uma conferência, espera a pessoa terminar
        guard working == nil, preview == nil, let organizer, let executor = executor() else { return checkRules(in: 5, then: wait) }
        isCheckingRules = true
        Task {
            let result = await Task { try await organizer.check(executor) }.result
            isCheckingRules = false
            watchFolders()
            switch result {
            case let .success(outcome):
                ruleProblem = outcome.unreadable.isEmpty ? nil : "Sem acesso a \(outcome.unreadable.formatted(.list(type: .and).locale(Locale(identifier: "pt_BR"))))"
                filesInUse = outcome.inUse
                for record in outcome.records {
                    let place = rules.list.first { record.items.first?.source.hasPrefix($0.folder(in: home) + "/") == true }?.place ?? ""
                    if let notice = RuleNotice(record, place: place, home: home) { notify(notice) }
                }
                if !outcome.records.isEmpty { loadHistory(); forget(Set(outcome.records.flatMap(\.items).filter { $0.status == .done }.map(\.source))) }
                if mustCheckAgain { mustCheckAgain = false; return checkRules() }
                let next = wait ?? settle + 1
                if outcome.isWaiting { checkRules(in: next, then: min(next * 2, 600)) } else if !outcome.unreadable.isEmpty { checkRules(in: 600, then: nil) }
            case let .failure(error):
                mustCheckAgain = false
                ruleProblem = "As regras pararam: o histórico não gravou. (\(error))"
                checkRules(in: 600, then: nil)
            }
        }
    }

    private func checkRules(in seconds: TimeInterval, then wait: TimeInterval?) {
        ruleTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.checkRules(wait: wait) }
        }
    }

    /// Tira das telas o que saiu do lugar, sem refazer a análise nem mexer no que a pessoa marcou.
    private func forget(_ gone: Set<String>) {
        guard !gone.isEmpty else { return }
        groups = groups.mapValues { $0.compactMap { $0.without(gone) } }
        suggestions = suggestions.compactMap { $0.without(gone) }
    }

    // MARK: Finder e Ajustes

    static func reveal(_ paths: [String]) {
        NSWorkspace.shared.activateFileViewerSelecting(paths.prefix(20).map { URL(fileURLWithPath: $0) })
    }

    static func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}
