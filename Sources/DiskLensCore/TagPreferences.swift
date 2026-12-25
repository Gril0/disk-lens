import Foundation

/// Os nomes que a pessoa prefere. O app aprende com eles e para de sugerir o genérico.
public struct TagPreferences: Codable, Sendable, Equatable {
    /// assunto sugerido → nome da pessoa: "Trabalho" vira o nome da empresa
    public private(set) var topics: [String: String] = [:]
    /// nomes criados por ela; um item que tenha um deles no nome recebe a sugestão certa
    public private(set) var names: [String] = []
    /// escolha para um item só: caminho → nome
    public private(set) var items: [String: String] = [:]

    public init() {}

    public func name(for topic: String) -> String { topics[topic] ?? topic }

    /// `always` troca o assunto daqui para frente; sem ele, vale só para estes itens.
    public mutating func rename(_ paths: [String], to name: String, topic: String?, always: Bool) {
        if !names.contains(where: { FinderTag.same($0, name) }), !TagAdvisor.subjects.contains(where: { FinderTag.same($0, name) }) { names.append(name) }
        if always, let topic {
            topics[topic] = FinderTag.same(topic, name) ? nil : name
            for path in paths { items[path] = nil }
        } else { for path in paths { items[path] = name } }
    }

    /// Escolha do item, depois um nome conhecido dentro do nome do arquivo, depois o assunto.
    func tag(path: String, topic: String?, inUse: [String]) -> String? {
        if let chosen = items[path] { return chosen }
        let plain = LooseFileSorter.plain((path as NSString).lastPathComponent)
        // o mais longo primeiro: "Escola Azul Norte" antes de "Escola Azul"
        let match = (names + inUse).filter { $0.count >= 3 }.sorted { $0.count > $1.count }.first { name in
            plain.range(of: "(^|[^a-z0-9])\(NSRegularExpression.escapedPattern(for: LooseFileSorter.plain(name)))($|[^a-z0-9])", options: .regularExpression) != nil
        }
        return match ?? topic.map(name(for:))
    }
}
