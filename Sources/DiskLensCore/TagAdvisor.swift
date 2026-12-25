import Foundation

/// Sugere tags de assunto pelo nome e pelo que o app sabe da pasta. Tipo e origem são filtros, não tags.
public enum TagAdvisor {
    public static let subjects = ["Faculdade", "Trabalho", "Recibos", "Código", "Pessoal", "Jogos"]

    /// Sem uma pista clara, não sugere nada.
    static func folder(_ name: String, holdsCode: Bool) -> String? {
        if holdsCode { return "Código" }
        let plain = LooseFileSorter.plain(name)
        func has(_ words: [String]) -> Bool { LooseFileSorter.has(plain, words) }
        if has(["paradox", "steam", "jogos", "games", "minecraft"]) { return "Jogos" }
        // dinheiro pesa mais: "pagamento das aulas" é recibo, não faculdade
        if has(["recibo", "nota fiscal", "notas fiscais", "fatura", "comprovante", "boleto", "imposto", "pagamento", "extrato"]) { return "Recibos" }
        if has(["faculdade", "universidade", "escola", "goodnotes", "tcc", "semestre", "disciplina"]) { return "Faculdade" }
        if has(["trabalho", "cliente", "relatorio", "contrato", "proposta", "orcamento", "empresa", "reuniao"]) { return "Trabalho" }
        if has(["viagem", "viagens", "familia", "pessoal", "casamento", "aniversario", "ferias"]) { return "Pessoal" }
        return nil
    }

    static func file(_ name: String) -> String? { LooseFileSorter.target(name).map(\.folder).flatMap { ["Faculdade", "Trabalho", "Recibos"].contains($0) ? $0 : nil } }
}
