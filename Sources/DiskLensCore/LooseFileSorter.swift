import Foundation

/// Separa arquivos soltos por nome e tipo, sem abrir nenhum.
public enum LooseFileSorter {
    public enum Kind: String, CaseIterable, Sendable {
        case pdf = "PDFs", sheet = "Planilhas", text = "Textos", image = "Imagens", video = "Vídeos", audio = "Áudios"
        case archive = "Compactados", installer = "Instaladores", unknown = "Outros"
    }

    private static let extensions: [Kind: Set<String>] = [
        .pdf: ["pdf"], .sheet: ["xls", "xlsx", "csv", "numbers", "ods", "tsv"],
        .text: ["doc", "docx", "txt", "md", "pages", "rtf", "odt", "ppt", "pptx", "key", "epub", "html", "json", "xml", "log", "yaml", "yml"],
        .image: ["png", "jpg", "jpeg", "heic", "gif", "webp", "svg", "tiff", "bmp", "psd", "ai"], .video: ["mp4", "mov", "mkv", "avi", "webm", "m4v"],
        .audio: ["mp3", "m4a", "wav", "aac", "flac", "ogg", "opus", "aiff"], .archive: ["zip", "rar", "7z", "tar", "gz", "tgz", "xz"], .installer: ["dmg", "pkg", "iso"],
    ]

    public static func kind(_ name: String) -> Kind {
        let ending = (name as NSString).pathExtension.lowercased()
        return extensions.first { $0.value.contains(ending) }?.key ?? .unknown
    }

    /// uma extensão qualquer deste tipo
    static func ending(_ kind: Kind) -> String? { extensions[kind]?.min() }

    /// escondidos, travas do Office e downloads que ainda não terminaram ficam de fora
    public static func isIgnored(_ name: String) -> Bool {
        name.hasPrefix(".") || name.hasPrefix("~$") || ["crdownload", "download", "part", "partial", "tmp"].contains((name as NSString).pathExtension.lowercased())
    }

    /// sem acento e em minúsculas, para comparar
    static func plain(_ name: String) -> String { name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased() }

    /// alguma palavra começa assim
    static func has(_ plain: String, _ words: [String]) -> Bool { words.contains { plain.range(of: "(^|[^a-z])\($0)", options: .regularExpression) != nil } }

    public static func target(_ name: String) -> (place: String, folder: String)? {
        let plain = plain(name)
        func has(_ words: [String]) -> Bool { Self.has(plain, words) }
        let isClass = has(["aula", "prova", "exercicio", "faculdade", "disciplina", "apostila", "semestre", "tcc", "lista de ex"])
        switch kind(name) {
        case .pdf, .sheet, .text:
            if has(["nota fiscal", "nf-?e", "danfe", "recibo", "comprovante", "boleto", "fatura", "pix", "pagamento", "holerite", "extrato"]) { return ("Documentos", "Recibos") }
            if isClass { return ("Documentos", "Faculdade") }
            if has(["contrato", "proposta", "orcamento", "relatorio", "cliente", "reuniao", "ata "]) { return ("Documentos", "Trabalho") }
            return ("Documentos", kind(name).rawValue)
        case .image:
            if has(["captura de tela", "screenshot", "screen shot", "cleanshot"]) { return ("Fotos", "Capturas de tela") }
            return ("Fotos", has(["foto em"]) ? "Câmera do Mac" : "Imagens salvas")
        case .video:
            if has(["gravacao de tela", "screen recording"]) || plain.range(of: #"^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
                return ("Vídeos", "Gravações de tela")
            }
            return ("Vídeos", isClass ? "Aulas" : "Vídeos salvos")
        case .audio:
            if isClass { return ("Música", "Gravações de aula") }
            return ("Música", has(["gravacao", "nova gravacao", "new recording", "ptt", "audio"]) ? "Gravações de voz" : "Músicas salvas")
        case .archive, .installer, .unknown: return nil
        }
    }

    public static func look(_ kind: Kind) -> (symbol: String, hue: Hue) {
        switch kind {
        case .pdf: ("doc.text.fill", .red)
        case .sheet: ("tablecells.fill", .green)
        case .text: ("doc.fill", .blue)
        case .image: ("photo.fill", .sky)
        case .video: ("video.fill", .pink)
        case .audio: ("music.note", .violet)
        case .archive: ("shippingbox.fill", .gray)
        case .installer: ("arrow.down.to.line", .orange)
        case .unknown: ("questionmark", .yellow)
        }
    }

    /// `folder` é o caminho do lugar; `path` dá o caminho de outro lugar; `exists` diz se a pasta de destino já existe nele.
    static func groups(_ files: [ScanResult.File], place: String, folder: String, path: (String) -> String?, exists: (String, String) -> Bool) -> [OrganizeGroup] {
        let byKind = Dictionary(grouping: files.filter { !isIgnored($0.name) }) { kind($0.name) }
        return Kind.allCases.compactMap { kind in
            guard let list = byKind[kind] else { return nil }
            var targets: [String: Int] = [:], destination: String?
            for file in list { if let target = target(file.name) { destination = target.place; targets[target.folder, default: 0] += 1 } }
            let look = look(kind)
            return OrganizeGroup(id: place + kind.rawValue, name: kind.rawValue, count: list.count, bytes: list.reduce(0) { $0 + $1.bytes }, symbol: look.symbol, hue: look.hue,
                                 destination: destination, targets: targets.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                                     .map { .init(folder: $0.key, count: $0.value, isNew: !exists(destination ?? "", $0.key)) },
                                 files: list.map { file in
                                     let destination = target(file.name).flatMap { target in path(target.place).map { $0 + "/" + target.folder } }
                                     return ChangeRequest(source: folder + "/" + file.name, modified: file.modified, folder: destination, bytes: file.bytes)
                                 }, isLocked: false, decision: targets.isEmpty ? .keep : .move)
        }
    }
}
