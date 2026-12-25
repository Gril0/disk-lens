import Foundation

/// Tags do Finder, lidas e gravadas no próprio item. Ficam no atributo que o Finder e o Spotlight usam.
public enum FinderTag {
    private static let attribute = "com.apple.metadata:_kMDItemUserTags"
    /// cor do Finder para os assuntos conhecidos: 1 cinza, 2 verde, 3 roxo, 4 azul, 5 amarelo, 6 vermelho, 7 laranja
    private static let colors = ["faculdade": 5, "trabalho": 4, "código": 3, "pessoal": 6, "recibos": 2, "jogos": 7]

    struct Problem: Error { let code: Int32 }

    /// Nome que dá para usar como tag, ou nil.
    public static func name(_ text: String) -> String? {
        let clean = String(String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty || clean.count > 40 ? nil : clean
    }

    public static func read(_ path: String) -> [String] { ((try? raw(path)) ?? []).map(title).filter { !$0.isEmpty } }

    public static func has(_ path: String, _ tag: String) -> Bool { read(path).contains { same($0, tag) } }

    /// Soma às tags que já existem, com as cores delas.
    static func add(_ path: String, _ tag: String) throws { try write(path, try raw(path) + ["\(tag)\n\(colors[tag.lowercased()] ?? 0)"]) }

    /// Tira só esta tag.
    static func remove(_ path: String, _ tag: String) throws { try write(path, try raw(path).filter { !same(title($0), tag) }) }

    static func same(_ one: String, _ other: String) -> Bool { one.compare(other, options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "pt_BR")) == .orderedSame }

    /// "Trabalho\n4": o nome e a cor
    private static func title(_ entry: String) -> String { String(entry.split(separator: "\n", omittingEmptySubsequences: false).first ?? "") }

    private static func raw(_ path: String) throws -> [String] {
        let size = getxattr(path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        if size < 0 { if errno == ENOATTR { return [] }; throw Problem(code: errno) }
        guard size > 0 else { return [] }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(path, attribute, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        guard read == size else { throw Problem(code: read < 0 ? errno : EIO) }
        // formato desconhecido: melhor parar do que apagar as tags da pessoa
        guard let list = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String] else { throw Problem(code: EFTYPE) }
        return list
    }

    private static func write(_ path: String, _ entries: [String]) throws {
        if entries.isEmpty {
            guard removexattr(path, attribute, XATTR_NOFOLLOW) == 0 || errno == ENOATTR else { throw Problem(code: errno) }
            return
        }
        let data = try PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)
        guard data.withUnsafeBytes({ setxattr(path, attribute, $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) }) == 0 else { throw Problem(code: errno) }
    }
}
