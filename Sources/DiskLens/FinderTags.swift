import CoreServices
import DiskLensCore
import Foundation

/// Um arquivo ou pasta que já tem tag do Finder.
struct TaggedItem: Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case folder = "Pastas", pdf = "PDFs", sheet = "Planilhas", image = "Imagens", other = "Outros" }
    var id: String { path }
    let path: String, tags: [String], isFolder: Bool, lastUse: Date?

    var name: String { (path as NSString).lastPathComponent }
    /// pasta onde está, com o mesmo nome que o Explorar usa
    var folder: String {
        let name = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return ["Documents": "Documentos", "Desktop": "Mesa", "Movies": "Vídeos", "Music": "Música", "Pictures": "Fotos"][name] ?? name
    }
    var kind: Kind {
        if isFolder { return .folder }
        switch LooseFileSorter.kind(name) {
        case .pdf: return .pdf
        case .sheet: return .sheet
        case .image: return .image
        default: return .other
        }
    }

    /// cor fixa por nome, para a mesma tag ter sempre a mesma cor
    static func hue(_ tag: String) -> Hue {
        // as mesmas cores que o Finder mostra nas tags criadas pelo app
        let known: [String: Hue] = ["faculdade": .yellow, "trabalho": .blue, "código": .violet, "pessoal": .pink, "recibos": .teal, "jogos": .orange]
        if let hue = known[tag.lowercased()] { return hue }
        let colors: [Hue] = [.yellow, .blue, .violet, .pink, .teal, .orange, .sky, .green]
        return colors[tag.unicodeScalars.reduce(0) { $0 + Int($1.value) } % colors.count]
    }
}

enum FinderTags {
    /// Tudo o que tem tag: o que o Spotlight conhece, conferido no próprio item, mais as pastas e arquivos que o app acompanha.
    /// O Spotlight demora a notar uma tag nova; ler direto mostra na hora.
    static func all(home: String, candidates: [String]) -> [TaggedItem] {
        let known = Dictionary(read(home: home).map { ($0.path, $0) }) { first, _ in first }
        return Set(known.keys).union(candidates).compactMap { path in
            let tags = FinderTag.read(path)
            guard !tags.isEmpty else { return nil }
            var isFolder: ObjCBool = false
            FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
            return TaggedItem(path: path, tags: tags, isFolder: isFolder.boolValue, lastUse: known[path]?.lastUse ?? (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date)
        }
    }

    /// Quando o arquivo foi aberto pela última vez ou chegou na pasta, o que for mais novo.
    static func lastUse(_ path: String) -> Int64? {
        let opened = MDItemCreate(nil, path as CFString).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
        let added = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
        return [opened, added].compactMap(\.self).max().map { Int64($0.timeIntervalSince1970) }
    }

    /// Pergunta ao Spotlight, que já tem isso pronto. Só lê.
    static func read(home: String) -> [TaggedItem] {
        guard let query = MDQueryCreate(nil, "kMDItemUserTags == '*'" as CFString, nil, nil) else { return [] }
        MDQuerySetSearchScope(query, [home] as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            guard let raw = MDQueryGetResultAtIndex(query, index) else { return nil }
            let item = unsafeBitCast(raw, to: MDItem.self)
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, let tags = MDItemCopyAttribute(item, "kMDItemUserTags" as CFString) as? [String] else { return nil }
            // o Spotlight junta a cor ao nome: "Trabalho\n4"
            let names = tags.map { String($0.split(separator: "\n").first ?? "") }.filter { !$0.isEmpty }
            let type = MDItemCopyAttribute(item, kMDItemContentType) as? String
            return TaggedItem(path: path, tags: names, isFolder: type == "public.folder", lastUse: MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date)
        }
    }
}
