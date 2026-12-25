import Foundation

public enum ChangeKind: String, Sendable, CaseIterable { case move, tag, trash }

/// Uma mudança pedida para um item, ainda sem tocar no disco.
public struct ChangeRequest: Sendable, Equatable {
    public let source: String
    /// data de modificação vista na análise; se mudou de lá para cá, o item é pulado
    public let modified: Int64?
    /// pasta de destino; vazio quando vai para a Lixeira
    public let folder: String?
    public let bytes: Int64
    /// tag que o item vai receber
    public let tag: String?
    /// a cópia igual que fica no lugar deste; sem ela, este não sai
    public let twin: Twin?

    public struct Twin: Sendable, Equatable { public let path: String, size: Int64, modified: Int64
        public init(path: String, size: Int64, modified: Int64) { self.path = path; self.size = size; self.modified = modified } }

    public init(source: String, modified: Int64? = nil, folder: String? = nil, bytes: Int64 = 0, tag: String? = nil, twin: Twin? = nil) {
        self.twin = twin; self.source = source; self.modified = modified; self.folder = folder; self.bytes = bytes; self.tag = tag
    }
}

/// O que ficou registrado de uma mudança aprovada.
public struct ChangeRecord: Identifiable, Sendable {
    public enum Author: String, Sendable { case person = "Você", rule = "Regra automática", assistant = "Sugestão da IA, aprovada por você" }
    public struct Item: Sendable, Equatable {
        public enum Status: String, Sendable { case pending, done, skipped, undone }
        public let position: Int, source: String, bytes: Int64
        public var tag: String? = nil
        public var result: String?, file: UInt64 = 0, status: Status = .pending, note = ""
    }

    public let id: String, kind: ChangeKind, title: String, date: Date, author: Author
    public var items: [Item], createdFolders: [String] = []

    public func count(_ status: Item.Status) -> Int { items.reduce(0) { $0 + ($1.status == status ? 1 : 0) } }
    public var canUndo: Bool { items.contains { $0.status == .done } }
}

/// As travas. Valem para qualquer origem: pessoa, regra ou IA.
public struct SafetyGuard: Sendable {
    public let home: String
    /// nomes e identificadores dos apps abertos, em minúsculas
    public let runningApps: Set<String>
    public static let mainFolders: Set = ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public", "Applications", "Sites"]

    public init(home: String, runningApps: Set<String> = []) { self.home = home; self.runningApps = runningApps }

    struct Facts { let device: Int32, file: UInt64, isFolder: Bool }

    static func facts(_ path: String) -> (stat, Facts)? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return (info, Facts(device: info.st_dev, file: info.st_ino, isFolder: info.st_mode & S_IFMT == S_IFDIR))
    }

    /// Sem "..", "." nem barra dobrada: o caminho escrito é o caminho de verdade.
    private static func isClean(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.dropFirst().split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    /// Motivo para não fazer, ou nil quando está tudo certo.
    public func problem(_ request: ChangeRequest, _ kind: ChangeKind) -> String? {
        let path = request.source
        guard path.hasPrefix(home + "/"), Self.isClean(path) else { return "Fica fora da sua pasta pessoal" }
        let parts = path.dropFirst(home.count + 1).split(separator: "/").map(String.init), name = parts.last!
        if parts.count == 1, Self.mainFolders.contains(name) { return "É uma pasta principal do Mac" }
        if parts[0].hasPrefix(".") { return "É uma pasta escondida do sistema" }
        if parts[0] == "Library" {
            guard kind == .trash, parts.count == 3, parts[1] == "Caches", !name.hasPrefix("com.apple.") else { return "É uma pasta de dados dos apps" }
            if isOpen(name) { return "O app está aberto" }
        }
        // um atalho no meio do caminho poderia levar a outro lugar
        let parent = (path as NSString).deletingLastPathComponent
        guard let real = realpath(parent, nil).map({ pointer in defer { free(pointer) }; return String(cString: pointer) }), real == parent else { return "O caminho passa por um atalho" }
        guard let (info, facts) = Self.facts(path) else { return "Não existe mais" }
        let type = info.st_mode & S_IFMT
        guard type == S_IFREG || type == S_IFDIR else { return "É um atalho ou item especial" }
        if info.st_flags & UInt32(SF_DATALESS) != 0 { return "Está só na nuvem" }
        if info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | Int32(SF_RESTRICTED)) != 0 { return "Está bloqueado no Finder ou pelo macOS" }
        if kind == .tag {
            guard let tag = request.tag, FinderTag.name(tag) == tag else { return "O nome da tag não é válido" }
            // pasta de app também pode: a tag não muda nada de lugar
            return FinderTag.has(path, tag) ? "Já tem esta tag" : nil
        }
        if let modified = request.modified, modified != Int64(info.st_mtimespec.tv_sec) { return "Mudou depois da análise" }
        if let twin = request.twin {
            guard let (other, otherFacts) = Self.facts(twin.path), other.st_mode & S_IFMT == S_IFREG, otherFacts.file != facts.file, other.st_flags & UInt32(SF_DATALESS) == 0,
                  Int64(other.st_size) == twin.size, Int64(info.st_size) == twin.size, Int64(other.st_mtimespec.tv_sec) == twin.modified else { return "A outra cópia mudou ou sumiu" }
        }
        if facts.isFolder {
            if kind == .move { return "Só arquivos soltos são movidos" }
            if parts[0] != "Library", !FolderKnowledge.facts(name: name, isProject: Self.facts(path + "/.git") != nil, symbol: "").movable { return "Pertence a um app ou projeto" }
        }
        if kind == .move {
            guard let folder = request.folder, folder.hasPrefix(home + "/"), Self.isClean(folder) else { return "O destino não é válido" }
            let target = folder.dropFirst(home.count + 1).split(separator: "/").map(String.init)
            guard target.count == 2, Self.mainFolders.contains(target[0]), target[0] != "Library", let place = Self.facts(home + "/" + target[0]), place.1.isFolder else { return "O destino não é válido" }
            if place.1.device != facts.device { return "O destino fica em outro disco" }
            if let existing = Self.facts(folder), !existing.1.isFolder { return "Já existe um arquivo com o nome da pasta de destino" }
            if !FolderKnowledge.facts(name: target[1], isProject: Self.facts(folder + "/.git") != nil, symbol: "").movable { return "A pasta de destino é de um app ou projeto" }
        }
        return nil
    }

    private func isOpen(_ cache: String) -> Bool {
        let name = cache.lowercased()
        return runningApps.contains { $0 == name || $0.split(separator: ".").contains(Substring(name)) || name.hasPrefix($0 + ".") }
    }
}

/// Faz e desfaz. Cada item é independente: se um falhar, os outros seguem e o motivo fica registrado.
public struct ChangeExecutor: Sendable {
    public let safety: SafetyGuard, store: ChangeStore
    /// leva para a Lixeira e devolve onde o item ficou
    private let trash: @Sendable (String) throws -> String

    public init(safety: SafetyGuard, store: ChangeStore, trash: @escaping @Sendable (String) throws -> String = ChangeExecutor.systemTrash) {
        self.safety = safety; self.store = store; self.trash = trash
    }

    @Sendable public static func systemTrash(_ path: String) throws -> String {
        var result: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &result)
        guard let place = result?.path else { throw CocoaError(.fileNoSuchFile) }
        return place
    }

    @discardableResult
    public func run(_ kind: ChangeKind, title: String, author: ChangeRecord.Author = .person, _ requests: [ChangeRequest], progress: (Int) -> Void = { _ in }) throws -> ChangeRecord {
        var record = ChangeRecord(id: UUID().uuidString, kind: kind, title: title, date: .now, author: author,
                                  items: requests.enumerated().map { .init(position: $0, source: $1.source, bytes: $1.bytes, tag: $1.tag) })
        // o registro vem antes da mudança: se o app parar no meio, dá para saber o que aconteceu
        try store.insert(record)
        for (index, request) in requests.enumerated() {
            if let problem = safety.problem(request, kind) {
                record.items[index].status = .skipped
                record.items[index].note = problem
            } else {
                record.items[index].file = SafetyGuard.facts(request.source)?.1.file ?? 0
                do {
                    switch kind {
                    case .move: try move(request, &record, index)
                    case .trash:
                        try store.update(record.id, record.items[index])
                        record.items[index].result = try trash(request.source)
                    case .tag:
                        record.items[index].result = request.source
                        try store.update(record.id, record.items[index])
                        try FinderTag.add(request.source, request.tag!)
                    }
                    record.items[index].status = .done
                } catch {
                    record.items[index].status = .skipped
                    record.items[index].note = Self.message(error)
                }
            }
            try store.update(record.id, record.items[index])
            progress(index + 1)
        }
        return record
    }

    private func move(_ request: ChangeRequest, _ record: inout ChangeRecord, _ index: Int) throws {
        let folder = request.folder!
        if SafetyGuard.facts(folder) == nil {
            record.createdFolders.append(folder)
            try store.setFolders(record.id, record.createdFolders)
            guard mkdir(folder, 0o755) == 0 else { throw Failure.system() }
        }
        for candidate in Self.names((request.source as NSString).lastPathComponent) {
            record.items[index].result = folder + "/" + candidate
            try store.update(record.id, record.items[index])
            if try Self.rename(request.source, folder + "/" + candidate) { return }
        }
        throw Failure("Já existem muitos arquivos com este nome no destino")
    }

    /// Devolve cada item para onde estava. O que não der fica como está, com o motivo.
    @discardableResult
    public func undo(_ id: String, progress: (Int) -> Void = { _ in }) throws -> ChangeRecord {
        guard var record = try store.record(id) else { throw Failure("Esta mudança não está mais no histórico") }
        var handled = 0
        for index in record.items.indices.reversed() where record.items[index].status == .done {
            let item = record.items[index]
            if record.kind == .tag {
                do {
                    guard let tag = item.tag, let place = try current(item) else { throw Failure("O item saiu do lugar ou foi trocado") }
                    try FinderTag.remove(place, tag)
                    record.items[index].status = .undone
                    record.items[index].note = ""
                } catch { record.items[index].note = Self.message(error) }
                try store.update(record.id, record.items[index])
                handled += 1
                progress(handled)
                continue
            }
            // o app parou no meio de uma reversão: este já tinha voltado
            if SafetyGuard.facts(item.source)?.1.file == item.file { record.items[index].status = .undone; try store.update(record.id, record.items[index]); continue }
            do {
                guard let place = item.result, let now = SafetyGuard.facts(place)?.1 else {
                    throw Failure(errno == EPERM || errno == EACCES ? "O macOS não deixou ler a Lixeira. Libere o Acesso Total ao Disco ou use Devolver, no Finder"
                        : record.kind == .trash ? "Não está mais na Lixeira" : "Saiu da pasta para onde foi levado")
                }
                guard now.file == item.file else { throw Failure("O item no lugar agora é outro") }
                let parent = (item.source as NSString).deletingLastPathComponent
                try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
                guard try Self.rename(place, item.source) else { throw Failure("Já existe outro item no lugar de origem") }
                record.items[index].status = .undone
                record.items[index].note = ""
            } catch { record.items[index].note = Self.message(error) }
            try store.update(record.id, record.items[index])
            handled += 1
            progress(handled)
        }
        // só remove as pastas que o app criou, e só se estiverem vazias
        for folder in record.createdFolders.reversed() { rmdir(folder) }
        return record
    }

    /// Onde o item está agora: no lugar de sempre, onde o próprio app o colocou ou para onde a pessoa o levou.
    private func current(_ item: ChangeRecord.Item) throws -> String? {
        func isSame(_ path: String) -> Bool { item.file != 0 && SafetyGuard.facts(path)?.1.file == item.file }
        if isSame(item.source) { return item.source }
        if let place = try store.records().filter({ $0.kind == .move }).flatMap(\.items).first(where: { $0.file == item.file && $0.status == .done && $0.result.map(isSame) == true })?.result { return place }
        guard let place = Self.path(of: item.file, near: safety.home), place.hasPrefix(safety.home + "/"), isSame(place) else { return nil }
        return place
    }

    /// O sistema sabe o caminho atual de um arquivo pelo número dele, mesmo com outro nome ou em outra pasta.
    private static func path(of file: UInt64, near folder: String) -> String? {
        var disk = statfs()
        guard file != 0, statfs(folder, &disk) == 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard fsgetpath(&buffer, buffer.count, &disk.f_fsid, file) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// Renomeia sem nunca sobrescrever. Falso quando o destino já existe.
    private static func rename(_ from: String, _ to: String) throws -> Bool {
        if renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 { return true }
        if errno == EEXIST { return false }
        throw Failure.system()
    }

    /// "nota.pdf", "nota 2.pdf", "nota 3.pdf"…
    private static func names(_ name: String) -> [String] {
        let base = (name as NSString).deletingPathExtension, ending = (name as NSString).pathExtension
        return [name] + (2...200).map { ending.isEmpty ? "\(base) \($0)" : "\(base) \($0).\(ending)" }
    }

    private static func message(_ error: Error) -> String {
        if let failure = error as? Failure { return failure.text }
        if let problem = error as? FinderTag.Problem { return [EPERM, EACCES].contains(problem.code) ? "O macOS não deixou" : problem.code == ENOTSUP ? "Este disco não aceita tags" : "Não consegui ler ou gravar as tags deste item" }
        let code = ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.code ?? (error as NSError).code
        return code == Int(EPERM) || code == Int(EACCES) || code == NSFileWriteNoPermissionError ? "O macOS não deixou" : error.localizedDescription
    }

    struct Failure: Error {
        let text: String
        init(_ text: String) { self.text = text }
        static func system() -> Failure {
            switch errno {
            case EPERM, EACCES: Failure("O macOS não deixou")
            case ENOENT: Failure("Não existe mais")
            case EXDEV: Failure("O destino fica em outro disco")
            case ENOSPC: Failure("O disco está cheio")
            default: Failure(String(cString: strerror(errno)))
            }
        }
    }
}
