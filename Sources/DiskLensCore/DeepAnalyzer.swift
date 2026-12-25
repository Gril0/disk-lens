import AppKit
import CryptoKit
import Darwin
import PDFKit

/// Análise profunda: lê o conteúdo dos arquivos, só nas pastas que a pessoa escolheu e só neste Mac. Não muda nada.
public final class DeepAnalyzer: @unchecked Sendable {
    public struct Options: Sendable {
        /// pastas lidas por inteiro e pastas em que só entram os arquivos soltos
        public var folders: Set<String> = [], loose: Set<String> = []
        public var findsCopies = true, readsText = false
        public init() {}
        public var isEmpty: Bool { (folders.isEmpty && loose.isEmpty) || !(findsCopies || readsText) }
    }

    public struct File: Sendable, Equatable { public let path: String, size: Int64, allocated: Int64, modified: Int64, id: UInt64 }

    /// Arquivos com o mesmo conteúdo. `keep` é a cópia que fica.
    public struct Copies: Sendable { 
        public let keep: File, others: [File]
        /// apagar estes não libera espaço: o disco já guarda uma vez só
        public let sharesSpace: Set<String>
    }

    public struct Result: Sendable {
        public var copies: [Copies] = [], subjects: [(path: String, tag: String)] = []
        public var files = 0, onlyInCloud = 0, unreadable = 0, isCancelled = false
        public var freeableBytes: Int64 { copies.flatMap { group in group.others.filter { !group.sharesSpace.contains($0.path) } }.reduce(0) { $0 + $1.allocated } }
    }

    public struct Progress: Sendable, Equatable { public var step = "Procurando arquivos", done = 0, total = 0 }

    static let smallest: Int64 = 10_000
    private let options: Options, home: String, preferences: TagPreferences, lock = NSLock()
    private var current = Progress(), cancelled = false

    public init(_ options: Options, home: String, preferences: TagPreferences = .init()) { self.options = options; self.home = home; self.preferences = preferences }

    public var progress: Progress { lock.withLock { current } }
    public func cancel() { lock.withLock { cancelled = true } }
    private var isCancelled: Bool { lock.withLock { cancelled } }
    private func show(_ step: String, _ done: Int, _ total: Int) { lock.withLock { current = Progress(step: step, done: done, total: total) } }

    /// Demora: chame fora da linha principal.
    public func run() -> Result {
        // além de pular o que está só na nuvem, o macOS recusa baixar nesta linha de trabalho
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_DEFAULT) }
        var result = Result(), files: [File] = [], seen = Set<UInt64>()
        for folder in options.loose.sorted() where isAllowed(folder) { walk(folder, false, &files, &seen, &result) }
        for folder in options.folders.sorted() where isAllowed(folder) { walk(folder, true, &files, &seen, &result) }
        result.files = files.count
        if options.findsCopies { result.copies = copies(files, &result) }
        if options.readsText { result.subjects = subjects(files, &result) }
        result.isCancelled = isCancelled
        return result
    }

    // MARK: arquivos

    /// Dentro de um lugar principal, sem atalho no caminho e sem app, projeto ou pasta escondida no meio.
    private func isAllowed(_ folder: String) -> Bool {
        guard folder.hasPrefix(home + "/"), let pointer = realpath(folder, nil) else { return false }
        defer { free(pointer) }
        let parts = folder.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        guard String(cString: pointer) == folder, let first = parts.first, AutoRule.folders.values.contains(first) else { return false }
        var path = home + "/" + first
        return parts.dropFirst().allSatisfy { path += "/" + $0; return Self.isPersonal($0, path) }
    }

    private static func isPersonal(_ name: String, _ path: String) -> Bool {
        !name.hasPrefix(".") && !DiskReport.isRegenerable(name) && FolderKnowledge.facts(name: name, isProject: SafetyGuard.facts(path + "/.git") != nil, symbol: "").movable
    }

    private func walk(_ root: String, _ goesDeeper: Bool, _ files: inout [File], _ seen: inout Set<UInt64>, _ result: inout Result) {
        guard let device = SafetyGuard.facts(root)?.1.device else { return }
        var stack = [root]
        while let folder = stack.popLast(), !isCancelled {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { result.unreadable += 1; continue }
            for name in names.sorted() where !LooseFileSorter.isIgnored(name) {
                let path = folder + "/" + name
                guard let (info, facts) = SafetyGuard.facts(path), facts.device == device else { continue }
                if info.st_flags & UInt32(SF_DATALESS) != 0 { result.onlyInCloud += 1; continue }
                if facts.isFolder { if goesDeeper, Self.isPersonal(name, path) { stack.append(path) }; continue }
                // hard link é o mesmo arquivo com dois nomes: conta uma vez
                guard info.st_mode & S_IFMT == S_IFREG, info.st_size > 0, seen.insert(facts.file).inserted else { continue }
                files.append(File(path: path, size: Int64(info.st_size), allocated: Int64(info.st_blocks) * 512, modified: Int64(info.st_mtimespec.tv_sec), id: facts.file))
            }
            show("Procurando arquivos", files.count, 0)
        }
    }

    // MARK: cópias

    private func copies(_ files: [File], _ result: inout Result) -> [Copies] {
        // cada passo só continua com o que ainda pode ser igual: tamanho, começo e fim, conteúdo inteiro
        let sameSize = Dictionary(grouping: files.filter { $0.size >= Self.smallest }, by: \.size).values.filter { $0.count > 1 }.flatMap(\.self)
        var ends: [String: [File]] = [:], done = 0
        for file in sameSize where !isCancelled {
            if let hash = Self.hash(file, onlyEnds: true, isCancelled: { false }) { ends["\(file.size) \(hash)", default: []].append(file) } else { result.unreadable += 1 }
            done += 1
            show("Comparando tamanhos", done, sameSize.count)
        }
        let likely = ends.values.filter { $0.count > 1 }.flatMap(\.self), total = Int(likely.reduce(0) { $0 + $1.size } / 1_000_000)
        var whole: [String: [File]] = [:], read: Int64 = 0
        for file in likely where !isCancelled {
            if let hash = Self.hash(file, onlyEnds: false, isCancelled: { self.isCancelled }) { whole["\(file.size) \(hash)", default: []].append(file) }
            read += file.size
            show("Conferindo o conteúdo, em MB", Int(read / 1_000_000), total)
        }
        guard !isCancelled else { return [] }
        return whole.values.filter { $0.count > 1 }.map { group in
            let sorted = group.sorted { Self.rank($0, home) < Self.rank($1, home) }, keep = sorted[0], place = Self.start(keep.path)
            return Copies(keep: keep, others: Array(sorted.dropFirst()), sharesSpace: Set(sorted.dropFirst().filter { place != nil && Self.start($0.path) == place }.map(\.path)))
        }
        .sorted { ($1.others.reduce(0) { $0 + $1.size }, $0.keep.path) < ($0.others.reduce(0) { $0 + $1.size }, $1.keep.path) }
    }

    /// Fica a cópia que parece a original: em pasta organizada, sem "cópia" no nome, a mais antiga e com o caminho mais curto.
    private static func rank(_ file: File, _ home: String) -> (Int, Int, Int64, Int, String) {
        let name = LooseFileSorter.plain(((file.path as NSString).lastPathComponent as NSString).deletingPathExtension), folder = (file.path as NSString).deletingLastPathComponent
        let isCopy = name.range(of: #"(copia|copy)( \d+)?$| \d{1,2}$|\(\d+\)$"#, options: .regularExpression) != nil
        return ([home + "/Downloads", home + "/Desktop"].contains(folder) ? 1 : 0, isCopy ? 1 : 0, file.modified, file.path.count, file.path)
    }

    /// nil quando o arquivo mudou ou não deixou ler
    private static func hash(_ file: File, onlyEnds: Bool, isCancelled: () -> Bool) -> String? {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_NOCACHE, 1) // não expulsa da memória o que os outros programas usam
        func isSame() -> Bool { var info = stat(); return fstat(descriptor, &info) == 0 && UInt64(info.st_ino) == file.id && Int64(info.st_size) == file.size && Int64(info.st_mtimespec.tv_sec) == file.modified }
        guard isSame() else { return nil }
        var digest = SHA256(), buffer = [UInt8](repeating: 0, count: onlyEnds ? 65_536 : 1_048_576), offset: Int64 = 0
        while offset < file.size {
            if isCancelled() { return nil }
            let count = pread(descriptor, &buffer, buffer.count, off_t(offset))
            guard count > 0 else { return nil }
            digest.update(data: buffer[..<count])
            offset += Int64(count)
            if onlyEnds, offset == 65_536 { offset = max(offset, file.size - 65_536) }
        }
        guard isSame() else { return nil }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Onde o conteúdo começa no disco. Dois arquivos no mesmo ponto são clones do APFS.
    private static func start(_ path: String) -> Int64? {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var place = log2phys()
        place.l2p_contigbytes = 4096
        place.l2p_devoffset = 0
        return fcntl(descriptor, F_LOG2PHYS_EXT, &place) >= 0 && place.l2p_devoffset > 0 ? place.l2p_devoffset : nil
    }

    // MARK: assunto

    private func subjects(_ files: [File], _ result: inout Result) -> [(path: String, tag: String)] {
        let readable = files.filter { ContentReader.canRead($0.path) && $0.size < 100_000_000 }
        var list: [(String, String)] = []
        for (index, file) in readable.enumerated() where !isCancelled {
            autoreleasepool {
                if let text = ContentReader.text(file.path), let tag = ContentAdvisor.tag(text, preferences) { list.append((file.path, tag)) }
            }
            show("Lendo textos", index + 1, readable.count)
        }
        return isCancelled ? [] : list
    }
}

/// O começo do texto de um arquivo. Fica só na memória, o tempo de descobrir o assunto.
enum ContentReader {
    private static let plain: Set = ["txt", "md", "csv", "tsv"], rich: [String: NSAttributedString.DocumentType] = ["docx": .officeOpenXML, "odt": .openDocument, "rtf": .rtf, "doc": .docFormat]
    private static let limit = 20_000

    static func canRead(_ path: String) -> Bool { let ending = (path as NSString).pathExtension.lowercased(); return ending == "pdf" || plain.contains(ending) || rich[ending] != nil }

    static func text(_ path: String) -> String? {
        let ending = (path as NSString).pathExtension.lowercased(), url = URL(fileURLWithPath: path)
        if ending == "pdf" {
            guard let document = PDFDocument(url: url), !document.isLocked else { return nil }
            return String((0..<min(3, document.pageCount)).compactMap { document.page(at: $0)?.string }.joined(separator: "\n").prefix(limit))
        }
        if let type = rich[ending] {
            guard let data = try? Data(contentsOf: url), data.count < 30_000_000 else { return nil }
            return (try? NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil)).map { String($0.string.prefix(limit)) }
        }
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 64_000) else { return nil }
        return String(String(decoding: data, as: UTF8.self).prefix(limit))
    }
}

/// Descobre o assunto pelo texto. Precisa de várias pistas diferentes: na dúvida, não sugere.
enum ContentAdvisor {
    private static let clues: [(topic: String, words: [String])] = [
        ("Recibos", ["cnpj", "valor total", "nota fiscal", "boleto", "vencimento", "codigo de barras", "linha digitavel", "comprovante", "pagador", "beneficiario", "fatura", "recibo"]),
        ("Faculdade", ["disciplina", "professor", "aluno", "matricula", "semestre", "bibliografia", "prova", "exercicio", "universidade", "faculdade", "ementa"]),
        ("Trabalho", ["contrato", "contratante", "contratada", "proposta comercial", "cliente", "reuniao", "escopo", "orcamento", "prazo de entrega", "clausula"]),
    ]

    static func tag(_ text: String, _ preferences: TagPreferences) -> String? {
        let plain = LooseFileSorter.plain(text)
        // um nome da pessoa citado mais de uma vez vale mais que o assunto genérico
        let named = preferences.names.filter { $0.count >= 3 }.map { ($0, count(LooseFileSorter.plain($0), plain)) }.filter { $0.1 >= 2 }.max { ($0.1, $1.0) < ($1.1, $0.0) }
        if let named { return named.0 }
        let found = clues.map { ($0.topic, $0.words.reduce(0) { $0 + (LooseFileSorter.has(plain, [$1]) ? 1 : 0) }) }.sorted { $0.1 > $1.1 }
        guard found[0].1 >= 3, found[0].1 > found[1].1 else { return nil }
        return preferences.name(for: found[0].0)
    }

    private static func count(_ name: String, _ text: String) -> Int {
        let pattern = "(?<![a-z0-9])\(NSRegularExpression.escapedPattern(for: name))(?![a-z0-9])"
        return (try? NSRegularExpression(pattern: pattern))?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0
    }
}

extension DeepAnalyzer.Result {
    /// O que vai para Revisar, desmarcado. `tags`: as que cada item já tem.
    public func suggestions(tags: (String) -> [String]) -> [Suggestion] {
        var list: [Suggestion] = []
        let extra: [ChangeRequest] = copies.flatMap { group -> [ChangeRequest] in
            group.others.map { file in
                ChangeRequest(source: file.path, modified: file.modified, bytes: group.sharesSpace.contains(file.path) ? 0 : file.allocated,
                              twin: .init(path: group.keep.path, size: group.keep.size, modified: group.keep.modified))
            }
        }
        if !extra.isEmpty {
            let shared = copies.reduce(0) { $0 + $1.sharesSpace.count }
            list.append(Suggestion(id: "extra-copias", kind: .trash, title: "Cópias iguais",
                                   reason: "Uma de cada fica onde está.\(shared > 0 ? " \(ByteText.count(shared, "cópia já divide", "cópias já dividem")) o espaço no disco: apagar não libera nada." : "")", changes: extra))
        }
        let byTag = Dictionary(grouping: subjects.filter { item in !tags(item.path).contains { FinderTag.same($0, item.tag) } }, by: \.tag)
        for (tag, items) in byTag.sorted(by: { ($1.value.count, $0.key) < ($0.value.count, $1.key) }) {
            let base = Suggestion.tag(tag, items.map { ChangeRequest(source: $0.path, tag: tag) }, id: "extra-conteudo-\(tag)")
            list.append(Suggestion(id: base.id, kind: .tag, title: base.title, reason: "Pelo texto: \(base.reason)", changes: base.changes))
        }
        return list
    }
}
