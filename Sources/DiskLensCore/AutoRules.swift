import Darwin
import Foundation

/// Regra aprovada para um lugar. Só move arquivos novos dos tipos escolhidos, e nunca manda nada para a Lixeira.
public struct AutoRule: Sendable, Equatable, Identifiable {
    /// lugar no app → pasta dentro da pasta pessoal
    public static let folders = ["Documentos": "Documents", "Downloads": "Downloads", "Mesa": "Desktop", "Vídeos": "Movies", "Música": "Music", "Fotos": "Pictures"]
    /// tipos que têm para onde ir; os outros ficam sempre como estão
    public static let kinds: [LooseFileSorter.Kind] = [.pdf, .sheet, .text, .image, .video, .audio]

    public var id: String { place }
    public let place: String, kinds: Set<LooseFileSorter.Kind>
    /// quando a pessoa aprovou; o que já estava no lugar não é tocado
    public let since: Date

    /// nil quando o lugar não aceita regra ou nenhum tipo foi escolhido
    public init?(place: String, kinds: Set<LooseFileSorter.Kind>, since: Date = .now) {
        let kinds = kinds.intersection(Self.kinds)
        guard Self.folders[place] != nil, !kinds.isEmpty else { return nil }
        self.place = place; self.kinds = kinds; self.since = since
    }

    public func folder(in home: String) -> String { home + "/" + Self.folders[place]! }

    public static func destination(_ kind: LooseFileSorter.Kind) -> String? { LooseFileSorter.target("x." + (LooseFileSorter.ending(kind) ?? ""))?.place }
}

/// As regras aprovadas e a pausa, como estão gravadas.
public struct AutoRules: Sendable, Equatable {
    public var list: [AutoRule] = [], isPaused = false
    public init() {}
    public subscript(_ place: String) -> AutoRule? { list.first { $0.place == place } }
    /// as que valem agora
    public var active: [AutoRule] { isPaused ? [] : list }
}

/// Procura arquivos novos nos lugares com regra e move os que já terminaram de chegar.
public actor AutoOrganizer {
    public struct Outcome: Sendable {
        public var records: [ChangeRecord] = []
        /// há arquivo novo que ainda não ficou quieto: vale olhar de novo daqui a pouco
        public var isWaiting = false
        /// arquivos prontos, mas que parecem estar em uso
        public var inUse: [String] = []
        /// lugares que o macOS não deixou ler
        public var unreadable: [String] = []
    }

    private struct Sighting: Equatable { let size: Int64, modified: Int, name: String }

    private let store: ChangeStore, settle: TimeInterval
    private let isOpen: @Sendable (String) -> Bool
    private var seen: [UInt64: (sighting: Sighting, date: Date)] = [:]

    /// `settle`: por quanto tempo o arquivo precisa ficar sem mudar antes de ser movido
    public init(store: ChangeStore, settle: TimeInterval = 60, isOpen: @escaping @Sendable (String) -> Bool = AutoOrganizer.isInUse) {
        self.store = store; self.settle = settle; self.isOpen = isOpen
    }

    /// Relê as regras do banco a cada lugar: desligar ou pausar vale na hora.
    public func check(_ executor: ChangeExecutor, now: Date = .now) throws -> Outcome {
        var outcome = Outcome(), present = Set<UInt64>()
        let handled = try store.filesAlreadyHandled()
        for place in try store.rules().active.map(\.place) {
            guard let rule = try store.rules().active.first(where: { $0.place == place }) else { continue }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: rule.folder(in: executor.safety.home)) else { outcome.unreadable.append(place); continue }
            let ready = candidates(rule, Set(names), executor.safety.home, handled, now, &present, &outcome).filter { executor.safety.problem($0, .move) == nil }
            guard !ready.isEmpty, try store.rules().active.contains(rule) else { continue }
            outcome.records.append(try executor.run(.move, title: "Arrumar \(place) sozinho", author: .rule, ready))
        }
        seen = seen.filter { present.contains($0.key) }
        return outcome
    }

    private func candidates(_ rule: AutoRule, _ names: Set<String>, _ home: String, _ handled: Set<UInt64>, _ now: Date, _ present: inout Set<UInt64>, _ outcome: inout Outcome) -> [ChangeRequest] {
        let folder = rule.folder(in: home)
        return names.sorted().compactMap { name in
            let path = folder + "/" + name
            guard !LooseFileSorter.isIgnored(name), rule.kinds.contains(LooseFileSorter.kind(name)), let target = LooseFileSorter.target(name), let place = AutoRule.folders[target.place],
                  let (info, facts) = SafetyGuard.facts(path), info.st_mode & S_IFMT == S_IFREG, !handled.contains(facts.file),
                  let added = Self.added(path), added > rule.since else { return nil }
            present.insert(facts.file)
            let sighting = Sighting(size: Int64(info.st_size), modified: info.st_mtimespec.tv_sec, name: name)
            // vazio ou com um pedaço ao lado: o navegador ainda está baixando
            let isArriving = info.st_size == 0 || ["crdownload", "part", "partial", "download"].contains { names.contains(name + "." + $0) }
            guard let before = seen[facts.file], before.sighting == sighting, !isArriving else { seen[facts.file] = (sighting, now); outcome.isWaiting = true; return nil }
            guard now.timeIntervalSince(before.date) >= settle else { outcome.isWaiting = true; return nil }
            guard !isOpen(path) else { outcome.isWaiting = true; outcome.inUse.append(path); return nil }
            return ChangeRequest(source: path, modified: Int64(info.st_mtimespec.tv_sec), folder: "\(home)/\(place)/\(target.folder)", bytes: Int64(info.st_blocks) * 512)
        }
    }

    /// Quando o item entrou na pasta. Não é a data do arquivo: um arquivo antigo que acabou de chegar também é novo aqui.
    static func added(_ path: String) -> Date? { try? URL(fileURLWithPath: path).resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate }

    /// Parece estar sendo usado, mesmo que nenhum programa segure o arquivo: muitos leem, soltam e gravam de novo ao salvar.
    /// `hasEditor`: há um programa aberto que edita este tipo.
    public static func isBusy(_ path: String, now: Date = .now, hasEditor: (String) -> Bool) -> Bool {
        if isInUse(path) || hasLock(path) { return true }
        // só conta o que a pessoa abriu depois que o arquivo chegou aqui
        guard let opened = openedAt(path), let added = added(path), opened >= added else { return false }
        let changed = SafetyGuard.facts(path).map { Date(timeIntervalSince1970: TimeInterval($0.0.st_mtimespec.tv_sec)) } ?? opened, age = now.timeIntervalSince(max(opened, changed))
        // depois de 8 horas sem abrir nem salvar, o programa aberto já não diz nada sobre este arquivo
        return age < 30 * 60 || (age < 8 * 3600 && hasEditor(path))
    }

    /// O Office deixa "~$nome" e o LibreOffice ".~lock.nome#" ao lado enquanto o arquivo está aberto. O Office corta as duas primeiras letras de nomes compridos.
    static func hasLock(_ path: String) -> Bool {
        let folder = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        return ["~$" + name, "~$" + name.dropFirst(2), ".~lock.\(name)#"].contains { SafetyGuard.facts(folder + "/" + $0) != nil }
    }

    /// Quando a pessoa abriu pela última vez, como o macOS anota no próprio arquivo.
    static func openedAt(_ path: String) -> Date? {
        var value = timespec()
        guard getxattr(path, "com.apple.lastuseddate#PS", &value, MemoryLayout<timespec>.size, 0, XATTR_NOFOLLOW) == MemoryLayout<timespec>.size, value.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(value.tv_sec))
    }

    /// Algum programa está com o arquivo aberto.
    @Sendable public static func isInUse(_ path: String) -> Bool {
        var list = [pid_t](repeating: 0, count: 64)
        let bytes = proc_listpidspath(UInt32(PROC_ALL_PIDS), 0, path, UInt32(PROC_LISTPIDSPATH_EXCLUDE_EVTONLY), &list, Int32(list.count * MemoryLayout<pid_t>.size))
        return bytes > 0 && list.prefix(Int(bytes) / MemoryLayout<pid_t>.size).contains { $0 > 0 && $0 != getpid() }
    }
}

/// Avisa quando algo entra ou sai de uma pasta. Olha só a pasta, não o que está dentro das subpastas.
public final class FolderWatcher {
    private let source: DispatchSourceFileSystemObject

    /// `gone`: a pasta foi apagada ou mudou de nome
    public init?(_ path: String, changed: @escaping @Sendable (_ gone: Bool) -> Void) {
        let file = open(path, O_EVTONLY)
        guard file >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .delete, .rename], queue: .global(qos: .utility))
        source.setEventHandler { [unowned source] in changed(!source.data.isDisjoint(with: [.delete, .rename])) }
        source.setCancelHandler { close(file) }
        source.activate()
        self.source = source
    }

    deinit { source.cancel() }
}
