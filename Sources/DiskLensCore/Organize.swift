import Foundation

public enum Decision: Sendable, CaseIterable { case move, keep, trash }

/// Um grupo de arquivos parecidos (PDFs, vídeos…) e o que fazer com ele.
public struct OrganizeGroup: Identifiable, Sendable {
    public struct Target: Sendable, Equatable {
        public let folder: String, count: Int, isNew: Bool
        public init(folder: String, count: Int, isNew: Bool) { self.folder = folder; self.count = count; self.isNew = isNew }
    }

    public let id: String, name: String, count: Int, bytes: Int64, symbol: String, hue: Hue
    /// lugar de destino; vazio quando não há sugestão de mudança
    public let destination: String?
    public let targets: [Target]
    /// os arquivos do grupo, com a pasta de destino de cada um
    public let files: [ChangeRequest]
    /// pasta de app: não pode ser movida nem ir para a Lixeira
    public let isLocked: Bool
    public private(set) var decision: Decision

    public init(id: String, name: String, count: Int, bytes: Int64, symbol: String, hue: Hue, destination: String?, targets: [Target],
                files: [ChangeRequest] = [], isLocked: Bool, decision: Decision) {
        self.id = id; self.name = name; self.count = count; self.bytes = bytes; self.symbol = symbol; self.hue = hue
        self.destination = destination; self.targets = targets; self.files = files; self.isLocked = isLocked
        self.decision = isLocked ? .keep : decision
    }

    public var options: [Decision] {
        if isLocked { return [] }
        return targets.isEmpty ? [.keep, .trash] : [.move, .keep, .trash]
    }

    /// Ignora o que o grupo não aceita: é a trava das pastas de app.
    public mutating func decide(_ decision: Decision) {
        if options.contains(decision) { self.decision = decision }
    }
}

extension Suggestion {
    public static func tag(_ tag: String, _ changes: [ChangeRequest], id: String, topic: String? = nil, isOn: Bool = false) -> Suggestion {
        let names = changes.prefix(3).map { ($0.source as NSString).lastPathComponent }.joined(separator: ", ")
        return Suggestion(id: id, kind: .tag, title: "Tag \(tag)", reason: names + (changes.count > 3 ? " e mais \(changes.count - 3)" : ""), changes: changes, isOn: isOn, topic: topic)
    }

    /// A mesma sugestão com os nomes escolhidos pela pessoa: uma para cada nome diferente.
    public func renamingTags(_ names: [String: String]) -> [Suggestion] {
        var order: [String] = [], groups: [String: [ChangeRequest]] = [:]
        for change in changes {
            let wanted = names[change.source] ?? change.tag ?? "", tag = order.first { FinderTag.same($0, wanted) } ?? wanted
            if groups[tag] == nil { order.append(tag) }
            groups[tag, default: []].append(ChangeRequest(source: change.source, bytes: change.bytes, tag: tag))
        }
        return order.map { Suggestion.tag($0, groups[$0]!, id: "\(id)-\($0)", isOn: isOn) }
    }
    /// As escolhas do modo Organizar viram itens de Revisar.
    public static func organize(_ place: String, _ groups: [OrganizeGroup], isOn: Bool = false) -> [Suggestion] {
        let moves = groups.filter { $0.decision == .move }.flatMap { $0.files.filter { $0.folder != nil } }
        let trash = groups.filter { $0.decision == .trash }, destinations = OrganizeSummary(groups).destinations.map(\.place)
        var list: [Suggestion] = []
        if !moves.isEmpty {
            let names = destinations.formatted(.list(type: .and).locale(Locale(identifier: "pt_BR")))
            list.append(Suggestion(id: "organizar-\(place)", kind: .move, title: "Arrumar \(place)",
                                   reason: destinations == [place] ? "Separar os arquivos soltos em pastas, sem sair daqui" : "Levar os arquivos soltos para \(names)", changes: moves, isOn: isOn))
        }
        if !trash.isEmpty {
            list.append(Suggestion(id: "lixeira-\(place)", kind: .trash, title: "\(trash.map(\.name).joined(separator: ", ")) de \(place)", reason: "Você escolheu mandar para a Lixeira",
                                   changes: trash.flatMap(\.files).map { ChangeRequest(source: $0.source, modified: $0.modified, bytes: $0.bytes) }, isOn: isOn))
        }
        return list
    }
}

/// "Como vai ficar": destinos somados a partir das decisões.
public struct OrganizeSummary: Sendable {
    public struct Destination: Identifiable, Sendable {
        public var id: String { place }
        public let place: String
        public var targets: [OrganizeGroup.Target]
        public var count: Int { targets.reduce(0) { $0 + $1.count } }
    }

    public let destinations: [Destination], moveCount: Int, trashCount: Int, trashBytes: Int64
    public var isEmpty: Bool { moveCount == 0 && trashCount == 0 }

    public init(_ groups: [OrganizeGroup]) {
        var list: [Destination] = []
        for group in groups where group.decision == .move {
            guard let place = group.destination else { continue }
            let index = list.firstIndex { $0.place == place } ?? { list.append(Destination(place: place, targets: [])); return list.count - 1 }()
            for target in group.targets {
                if let same = list[index].targets.firstIndex(where: { $0.folder == target.folder }) {
                    let old = list[index].targets[same]
                    list[index].targets[same] = .init(folder: old.folder, count: old.count + target.count, isNew: old.isNew && target.isNew)
                } else { list[index].targets.append(target) }
            }
        }
        let trash = groups.filter { $0.decision == .trash }
        destinations = list
        moveCount = list.reduce(0) { $0 + $1.count }
        trashCount = trash.reduce(0) { $0 + $1.count }
        trashBytes = trash.reduce(0) { $0 + $1.bytes }
    }

    public var text: String {
        if isEmpty { return "Nada para mudar aqui" }
        var parts: [String] = []
        if moveCount > 0 { parts.append("\(ByteText.count(moveCount)) para mover") }
        if trashCount > 0 { parts.append("\(ByteText.size(trashBytes)) para a Lixeira") }
        return parts.joined(separator: ", ")
    }
}

/// Regras que se repetem sozinhas. Só existem depois de aprovadas, uma vez por lugar, e nunca mandam nada para a Lixeira.
public struct AutoRules: Sendable, Equatable {
    public private(set) var places: Set<String>
    public var isPaused: Bool

    public init(places: Set<String> = [], isPaused: Bool = false) { self.places = places; self.isPaused = isPaused }

    public mutating func approve(_ place: String) { places.insert(place) }
    public mutating func turnOff(_ place: String) { places.remove(place) }

    public func canRun(_ decision: Decision, in place: String) -> Bool {
        !isPaused && decision == .move && places.contains(place)
    }
}
