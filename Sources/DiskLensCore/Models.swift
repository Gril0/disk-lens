import Foundation

/// Cor com nome: o núcleo só escolhe qual, a interface decide o tom.
public enum Hue: String, Sendable, CaseIterable {
    case blue, azure, sky, violet, magenta, pink, red, ember, orange, yellow, green, teal, gray
}

/// Um lugar principal do Mac: Documentos, Downloads, Mesa…
public struct Place: Identifiable, Sendable {
    public var id: String { name }
    public let name: String, symbol: String, hue: Hue
    /// pasta no scan; o lugar Apps junta várias e não tem uma só
    public let node: Int?
    public let bytes: Int64, folders: [Folder]
}

public struct Folder: Identifiable, Sendable {
    /// caminho completo, ou o nome do app quando junta várias pastas
    public let id: String
    public let name: String
    /// quem criou: a pessoa ou um app
    public let origin: String
    public let bytes: Int64, files: Int, folders: Int, newest: Int64
    public let symbol: String, hue: Hue, tags: [String]
    /// pasta criada por app recebe tag, mas não sai do lugar
    public let movable: Bool
    public let note: String
    public let cleanupBytes: Int64
    public let node: Int?
}

public struct HeavyItem: Identifiable, Sendable { public var id: String { name }; public let name: String, bytes: Int64, hue: Hue, place: String? }

/// Uma sugestão para a pessoa revisar. Nada acontece sem aprovação.
public struct Suggestion: Identifiable, Sendable {
    public let id: String, kind: ChangeKind, title: String, reason: String
    public private(set) var changes: [ChangeRequest]
    /// assunto genérico de onde veio uma tag sugerida, para a pessoa poder trocar o nome dele
    public var topic: String?
    /// nunca vem marcada: quem escolhe é a pessoa. Marcar ou desmarcar vale para todos os itens
    public var isOn: Bool { didSet { if isOn != oldValue { off = [] } } }
    /// itens que a pessoa deixou de fora de uma sugestão marcada
    private var off: Set<String> = []
    /// pastas que a pessoa escolheu no lugar das sugeridas: item → pasta
    private var sent: [String: String] = [:]
    public var bytes: Int64 { changes.reduce(0) { $0 + $1.bytes } }
    public var count: Int { changes.count }
    /// arquivos da própria pessoa, que não dá para gerar de novo: não entram na conta do que dá para limpar
    public var isPersonal: Bool { [Self.bigID, Self.oldID].contains(id) }
    /// veio de fora da análise comum (IA, duplicados, conteúdo): continua em Revisar quando o disco é analisado de novo
    public var isExtra: Bool { id.hasPrefix("ia-") || id.hasPrefix("extra-") }
    static let bigID = "grandes-parados", oldID = "downloads-antigos"
    public var paths: [String] { changes.map(\.source) }
    public init(id: String, kind: ChangeKind, title: String, reason: String, changes: [ChangeRequest], isOn: Bool = false, topic: String? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.reason = reason; self.changes = changes; self.isOn = isOn; self.topic = topic
    }

    /// O que vai mudar se a pessoa aprovar: só os itens marcados.
    public var selected: [ChangeRequest] { isOn ? changes.filter { !off.contains($0.source) } : [] }
    public func isPicked(_ path: String) -> Bool { isOn && !off.contains(path) }

    public mutating func pick(_ path: String, _ on: Bool) {
        guard paths.contains(path), on != isPicked(path) else { return }
        var picked = Set(selected.map(\.source))
        if on { picked.insert(path) } else { picked.remove(path) }
        pickOnly(picked)
    }

    /// Deixa marcados só estes; item novo na lista nunca entra marcado.
    public mutating func pickOnly(_ picked: Set<String>) {
        let left = Set(paths).subtracting(picked)
        isOn = left.count < Set(paths).count
        off = isOn ? left : []
    }

    /// Troca a pasta de destino destes itens. Só muda a sugestão, nada no disco.
    public mutating func send(_ items: Set<String>, to folder: String) {
        guard kind == .move else { return }
        changes = changes.map { change in
            guard items.contains(change.source) else { return change }
            sent[change.source] = folder
            return ChangeRequest(source: change.source, modified: change.modified, folder: folder, bytes: change.bytes)
        }
    }

    /// Repete aqui os destinos escolhidos na versão anterior da mesma sugestão.
    public mutating func keepDestinations(of old: Suggestion) {
        for (folder, items) in Dictionary(grouping: old.sent, by: \.value) { send(Set(items.map(\.key)).intersection(paths), to: folder) }
    }
}

/// Algo que o app não entendeu ou não conseguiu ler. Em vez de adivinhar, ele pergunta.
public struct Doubt: Identifiable, Sendable {
    public enum Problem: Sendable { case unknown, noPermission, cloudOnly }
    public enum Answer: String, CaseIterable, Sendable { case mine = "É meu, manter", app = "É de um app", trash = "Pode ir para a Lixeira" }
    /// caminho completo
    public let id: String
    public let problem: Problem, name: String, clue: String, bytes: Int64
    public var answer: Answer?, explanation = ""
}

public struct Profile: Identifiable, Sendable, Equatable { public var id: String { name }; public let name: String, symbol: String, hue: Hue }

public enum ByteText {
    private static let brazil = Locale(identifier: "pt_BR")

    /// "84,6 GB", "210 MB", "18 KB": a unidade acompanha o tamanho
    public static func size(_ bytes: Int64) -> String {
        switch bytes {
        case 1_000_000_000...: gigabytes(bytes)
        case 1_000_000...: "\(bytes / 1_000_000) MB"
        case 1000...: "\(bytes / 1000) KB"
        default: bytes == 0 ? "0 KB" : "1 KB"
        }
    }

    /// "84,6 GB", na conta decimal que o Finder usa
    public static func gigabytes(_ bytes: Int64) -> String { String(format: "%.1f GB", locale: brazil, Double(bytes) / 1e9) }
    public static func ago(_ seconds: Int64, now: Date = .now) -> String {
        guard seconds > 0 else { return "sem data" }
        let days = Int(now.timeIntervalSince1970 - Double(seconds)) / 86400
        switch days {
        case ..<1: return "hoje"
        case 1: return "ontem"
        case ..<31: return "há \(days) dias"
        case ..<61: return "há 1 mês"
        case ..<365: return "há \(days / 30) meses"
        default: return days < 730 ? "há 1 ano" : "há \(days / 365) anos"
        }
    }

    public static func count(_ value: Int, _ one: String, _ many: String) -> String { "\(count(value)) \(value == 1 ? one : many)" }
    public static func count(_ value: Int) -> String { value.formatted(.number.locale(brazil)) }
}
