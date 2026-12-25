import Foundation

/// Como ordenar as pastas em Explorar.
public enum FolderOrder: String, CaseIterable, Sendable {
    case size = "Tamanho", name = "Nome", files = "Quantidade de arquivos", recent = "Mudança mais recente"

    public func sort(_ folders: [Folder]) -> [Folder] {
        func by<Value: Comparable>(_ value: (Folder) -> Value) -> [Folder] {
            folders.sorted { value($0) != value($1) ? value($0) > value($1) : Self.isBefore($0.name, $1.name) }
        }
        return switch self {
        case .size: by(\.bytes)
        case .name: folders.sorted { Self.isBefore($0.name, $1.name) }
        case .files: by(\.files)
        case .recent: by(\.newest)
        }
    }

    /// como no Finder: "Aula 2" antes de "Aula 10"
    static func isBefore(_ one: String, _ other: String) -> Bool { one.compare(other, options: [.caseInsensitive, .diacriticInsensitive, .numeric], locale: Locale(identifier: "pt_BR")) == .orderedAscending }
}

/// Um arquivo ou pasta para mostrar em uma lista.
public struct DiskItem: Identifiable, Sendable, Equatable {
    public var id: String { path }
    public let path: String, isFolder: Bool, bytes: Int64, modified: Int64
    public var name: String { (path as NSString).lastPathComponent }

    public init(path: String, isFolder: Bool, bytes: Int64, modified: Int64) { self.path = path; self.isFolder = isFolder; self.bytes = bytes; self.modified = modified }

    /// Sem repetir caminho, dos maiores para os menores; nome igual ao texto vem antes.
    public static func ranked(_ hits: [DiskItem], _ text: String, limit: Int = 200) -> [DiskItem] {
        var seen = Set<String>()
        let plain = LooseFileSorter.plain(text)
        func isBefore(_ one: DiskItem, _ other: DiskItem) -> Bool { one.bytes != other.bytes ? one.bytes > other.bytes : one.path < other.path }
        let unique = hits.filter { seen.insert($0.path).inserted }
        let same = unique.filter { LooseFileSorter.plain($0.name) == plain }, names = Set(same.map(\.path))
        let others = unique.filter { !names.contains($0.path) }
        return Array((same.sorted(by: isBefore) + others.sorted(by: isBefore)).prefix(limit))
    }
}

extension DiskReport {
    /// Procura no mapa que já está na memória: pastas e os arquivos guardados um a um. Não toca no disco.
    /// Não entra em pastas escondidas, em bibliotecas de apps nem no que as ferramentas de programação refazem.
    public func search(_ text: String) -> [DiskItem] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        func matches(_ name: String) -> Bool { name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        var hits: [DiskItem] = [], visited = Set<Int32>(), stack = places.compactMap(\.node)
        while let node = stack.popLast() {
            visited.insert(Int32(node))
            for child in scan.children(node).map(Int.init) {
                let item = scan.nodes[child]
                if item.name.hasPrefix(".") || Self.isRegenerable(item.name) { continue }
                if matches(item.name) { hits.append(DiskItem(path: scan.path(child), isFolder: true, bytes: item.bytes, modified: item.newest)) }
                if !FolderKnowledge.isBundle(item.name) { stack.append(child) }
            }
        }
        for file in scan.files where visited.contains(file.folder) && !file.name.hasPrefix(".") && matches(file.name) {
            hits.append(DiskItem(path: scan.path(Int(file.folder)) + "/" + file.name, isFolder: false, bytes: file.bytes, modified: file.modified))
        }
        return hits
    }

    /// O lugar e as pastas a abrir, da mais externa para a mais interna, para chegar até um caminho.
    public func trail(to path: String) -> (place: String, folders: [Folder])? {
        guard let place = places.first(where: { place in place.node.map { path.hasPrefix(scan.path($0) + "/") } ?? false }), var node = place.node else { return nil }
        var list: [Folder] = []
        for part in path.dropFirst(scan.path(node).count + 1).split(separator: "/") {
            guard let folder = folders(in: node).first(where: { $0.name == part }) else { return nil }
            list.append(folder)
            guard let next = folder.node else { break }
            node = next
        }
        return (place.name, list)
    }
}
