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

    /// O mesmo grupo sem os arquivos que já saíram; nil quando não sobra nenhum.
    public func without(_ paths: Set<String>) -> OrganizeGroup? {
        let left = files.filter { !paths.contains($0.source) }
        if left.count == files.count { return self }
        guard !left.isEmpty else { return nil }
        let folders = Dictionary(grouping: left.compactMap { $0.folder.map { ($0 as NSString).lastPathComponent } }) { $0 }.mapValues(\.count)
        return OrganizeGroup(id: id, name: name, count: left.count, bytes: left.reduce(0) { $0 + $1.bytes }, symbol: symbol, hue: hue, destination: destination,
                             targets: targets.compactMap { target in folders[target.folder].map { .init(folder: target.folder, count: $0, isNew: target.isNew) } },
                             files: left, isLocked: isLocked, decision: decision)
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

    /// A mesma sugestão sem os itens que já saíram; nil quando não sobra nenhum.
    public func without(_ paths: Set<String>) -> Suggestion? {
        let left = changes.filter { !paths.contains($0.source) }
        if left.count == changes.count { return self }
        guard !left.isEmpty else { return nil }
        var item = kind == .tag && left[0].tag != nil ? Suggestion.tag(left[0].tag!, left, id: id, topic: topic) : Suggestion(id: id, kind: kind, title: title, reason: reason, changes: left, topic: topic)
        item.keepDestinations(of: self)
        item.pickOnly(Set(selected.map(\.source)))
        return item
    }

    /// Só os itens que passam no filtro; nil quando não sobra nenhum.
    func keeping(_ isIncluded: (String) -> Bool) -> Suggestion? { without(Set(paths.filter { !isIncluded($0) })) }

    /// A mesma sugestão com os nomes escolhidos pela pessoa: uma para cada nome diferente.
    public func renamingTags(_ names: [String: String]) -> [Suggestion] {
        var order: [String] = [], groups: [String: [ChangeRequest]] = [:]
        for change in changes {
            let wanted = names[change.source] ?? change.tag ?? "", tag = order.first { FinderTag.same($0, wanted) } ?? wanted
            if groups[tag] == nil { order.append(tag) }
            groups[tag, default: []].append(ChangeRequest(source: change.source, bytes: change.bytes, tag: tag))
        }
        return order.map { tag in
            var item = Suggestion.tag(tag, groups[tag]!, id: "\(id)-\(tag)")
            item.pickOnly(Set(selected.map(\.source)))
            return item
        }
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
