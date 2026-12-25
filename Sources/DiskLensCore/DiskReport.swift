import Foundation

/// O que as telas mostram, tirado do scan. Só cálculo: não toca no disco.
public struct DiskReport: Sendable {
    public private(set) var places: [Place] = [], heaviest: [HeavyItem] = [], suggestions: [Suggestion] = []
    public private(set) var groups: [String: [OrganizeGroup]] = [:], doubts: [Doubt] = [], profiles: [Profile] = []
    /// arquivos da pessoa com 100 MB ou mais, dos maiores para os menores; a data é a do último uso conhecido
    public private(set) var bigFiles: [DiskItem] = []
    public static let bigFile: Int64 = 100_000_000
    private var leftoverNodes: [Int] = [], tags: [String: [String]]
    public let scan: ScanResult, estimate: VolumeEstimate, home: String
    /// pastas dos lugares principais que têm tag
    public private(set) var taggedFolders = 0, totalFolders = 0

    /// sistema, itens menores e o que não pôde ser lido
    public var otherBytes: Int64 { max(0, estimate.usedBytes - heaviest.reduce(0) { $0 + $1.bytes }) }
    public var cleanupBytes: Int64 { suggestions.filter { $0.kind == .trash && !$0.isPersonal }.reduce(0) { $0 + $1.bytes } }

    /// Pastas refeitas pelas ferramentas de programação. A irmã, quando há, evita confundir com uma pasta da pessoa.
    private static let regenerable: [String: String?] = ["node_modules": nil, "__pycache__": nil, "DerivedData": nil, ".next": nil, ".turbo": nil, ".parcel-cache": nil,
                                                         ".build": "Sources", "target": "src"]
    static func isRegenerable(_ name: String) -> Bool { regenerable[name] == .some(nil) }
    private static let mainPlaces: [(name: String, folder: String, symbol: String, hue: Hue)] = [
        ("Documentos", "Documents", "folder.fill", .blue), ("Downloads", "Downloads", "arrow.down.to.line", .teal), ("Mesa", "Desktop", "menubar.dock.rectangle", .magenta),
        ("Vídeos", "Movies", "video.fill", .pink), ("Música", "Music", "music.note", .violet), ("Fotos", "Pictures", "photo.fill", .sky),
    ]
    private static let palette: [Hue] = [.blue, .violet, .pink, .orange, .teal, .yellow, .sky, .ember, .green, .magenta]

    /// caminhos cujos arquivos o scan precisa guardar um a um
    public static func looseFolders(home: String) -> Set<String> { Set(mainPlaces.map { "\(home)/\($0.folder)" }) }

    /// `tags`: caminho → tags do Finder. `appName`: identificador de um app → nome que a pessoa conhece.
    /// `lastUse`: quando o arquivo foi aberto ou chegou na pasta; a data de modificação sozinha engana.
    public init(scan: ScanResult, estimate: VolumeEstimate, home: String, tags: [String: [String]] = [:], preferences: TagPreferences = .init(), now: Date = .now, lastUse: (String) -> Int64? = { _ in nil }, appName: (String) -> String? = { _ in nil }) {
        self.scan = scan; self.estimate = estimate; self.home = home; self.tags = tags
        guard let homeNode = scan.find(home) else { return }
        let leftovers = Self.leftovers(scan, homeNode)
        leftoverNodes = leftovers.map(\.folder)
        makePlaces(homeNode, appName)
        makeGroups(homeNode)
        makeSuggestions(homeNode, leftovers, now)
        makeOldFiles(now, lastUse)
        for place in places { suggestions += Suggestion.organize(place.name, groups[place.name] ?? []) }
        suggestions += tagSuggestions(preferences)
        makeHeaviest()
        makeDoubts(homeNode, now)
        makeProfiles(homeNode)
    }

    /// Itens cujas tags o app lê direto no disco: pastas e arquivos soltos dos lugares principais.
    public static func tagCandidates(_ scan: ScanResult, home: String) -> [String] {
        let nodes = mainPlaces.compactMap { scan.find("\(home)/\($0.folder)") }, places = Set(nodes)
        return nodes.flatMap { scan.children($0).map { scan.path(Int($0)) } } + scan.files.filter { places.contains(Int($0.folder)) }.map { scan.path(Int($0.folder)) + "/" + $0.name }
    }

    /// Tags que já existem na pasta pessoal e em quantos itens, das mais usadas para as menos.
    public var tagsInUse: [(name: String, count: Int)] {
        var names: [String: (String, Int)] = [:]
        for tag in tags.sorted(by: { $0.key < $1.key }).flatMap(\.value) { let key = tag.lowercased(); names[key] = (names[key]?.0 ?? tag, (names[key]?.1 ?? 0) + 1) }
        return names.values.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.map { (name: $0.0, count: $0.1) }
    }

    /// As pastas de verdade por trás de um lugar.
    public func roots(_ place: Place) -> [String] {
        if let node = place.node { return [scan.path(node)] }
        return place.name == "Nuvem" ? ["\(home)/Library/Mobile Documents", "\(home)/Library/CloudStorage"] : ["/Applications", "\(home)/Applications", "\(home)/Library/Application Support", "\(home)/Library/Containers", "\(home)/Library/Group Containers", "\(home)/Library/Caches"]
    }

    public func tags(of path: String) -> [String] { tags[path] ?? [] }

    public func tagSuggestions(_ preferences: TagPreferences) -> [Suggestion] {
        var found: [String: (changes: [ChangeRequest], topics: Set<String>)] = [:]
        let inUse = Array(Set(tags.values.flatMap { $0 }))
        func add(_ topic: String?, _ path: String, _ bytes: Int64) {
            guard let tag = preferences.tag(path: path, topic: topic, inUse: inUse), !tags(of: path).contains(where: { FinderTag.same($0, tag) }) else { return }
            // quem já tem a tag genérica não precisa de outra para o mesmo assunto
            if let topic, preferences.items[path] == nil, tags(of: path).contains(where: { FinderTag.same($0, topic) }) { return }
            let key = found.keys.first { FinderTag.same($0, tag) } ?? tag
            found[key, default: ([], [])].changes.append(ChangeRequest(source: path, bytes: bytes, tag: key))
            if let topic { found[key]!.topics.insert(topic) }
        }
        for place in places {
            guard let node = place.node else { continue }
            for folder in place.folders where folder.id.last != "/" {
                let holdsCode = scan.find(folder.id).map { item in scan.child(item, ".git") != nil || scan.children(item).contains { scan.child(Int($0), ".git") != nil } } ?? false
                add(TagAdvisor.folder(folder.name, holdsCode: holdsCode), folder.id, folder.bytes)
            }
            for file in scan.files where Int(file.folder) == node && !file.isCloudOnly && !LooseFileSorter.isIgnored(file.name) { add(TagAdvisor.file(file.name), scan.path(node) + "/" + file.name, file.bytes) }
        }
        return found.sorted { ($1.value.changes.count, $0.key) < ($0.value.changes.count, $1.key) }.map { tag, item in
            Suggestion.tag(tag, item.changes, id: "tag-\(tag)", topic: item.topics.count == 1 ? item.topics.first : nil)
        }
    }

    // MARK: lugares

    private mutating func makePlaces(_ homeNode: Int, _ appName: (String) -> String?) {
        for place in Self.mainPlaces {
            guard let node = scan.child(homeNode, place.folder) else { continue }
            var list = folders(in: node, symbol: "folder.fill")
            let loose = scan.files.filter { Int($0.folder) == node && !LooseFileSorter.isIgnored($0.name) }
            if !loose.isEmpty {
                list.append(Folder(id: scan.path(node) + "/", name: "Arquivos soltos", origin: loose.count == 1 ? "1 arquivo fora de pastas" : "\(ByteText.count(loose.count)) arquivos fora de pastas",
                                   bytes: loose.reduce(0) { $0 + $1.bytes }, files: loose.count, folders: 0, newest: loose.map(\.modified).max() ?? 0, symbol: "doc.on.doc.fill",
                                   hue: .gray, tags: [], movable: true, note: "Dá para separar por tipo e assunto no modo Organizar.", cleanupBytes: 0, node: nil))
            }
            list.sort { $0.bytes > $1.bytes }
            places.append(Place(name: place.name, symbol: place.symbol, hue: place.hue, node: node, bytes: scan.nodes[node].bytes, folders: list))
        }
        let cloud = ["Library/Mobile Documents", "Library/CloudStorage"].compactMap { scan.find("\(home)/\($0)") }.flatMap { scan.children($0).map(Int.init) }
        var clouds: [String: [Int]] = [:]
        for node in cloud where scan.nodes[node].files > 0 { clouds[FolderKnowledge.cloudName(scan.nodes[node].name), default: []].append(node) }
        places.append(merged("Nuvem", "icloud.fill", .azure, clouds, origin: "Pasta de nuvem", symbol: "icloud.fill", movable: false,
                             note: "Mostra só o que está baixado neste Mac. O que está só na nuvem não é baixado."))
        places.append(merged("Apps", "shippingbox.fill", .orange, apps(appName), origin: "App e dados dele", symbol: "app.fill", movable: false,
                             note: "Soma o app e os dados que ele guarda. Para liberar espaço, use o próprio app ou desinstale."))
        let all = places.dropLast().flatMap(\.folders).filter { $0.node != nil }
        totalFolders = all.count
        taggedFolders = all.filter { !$0.tags.isEmpty }.count
    }

    public func folders(in node: Int, symbol: String = "folder.fill") -> [Folder] {
        let children = scan.children(node).map(Int.init).filter { !scan.nodes[$0].name.hasPrefix(".") }.sorted { scan.nodes[$0].bytes > scan.nodes[$1].bytes }
        return children.enumerated().map { position, child in
            let item = scan.nodes[child], path = scan.path(child)
            let facts = FolderKnowledge.facts(name: item.name, isProject: scan.child(child, ".git") != nil, symbol: symbol)
            let cleanup = leftoverNodes.filter { isInside($0, child) }.reduce(Int64(0)) { $0 + scan.nodes[$1].bytes }
            return Folder(id: path, name: item.name, origin: facts.origin, bytes: item.bytes, files: Int(item.files), folders: Int(item.folders), newest: item.newest,
                          symbol: facts.symbol, hue: Self.palette[position % Self.palette.count], tags: tags[path] ?? [], movable: facts.movable, note: facts.note,
                          cleanupBytes: cleanup, node: FolderKnowledge.isBundle(item.name) ? nil : child)
        }
    }

    private func merged(_ name: String, _ icon: String, _ hue: Hue, _ groups: [String: [Int]], origin: String, symbol: String, movable: Bool, note: String) -> Place {
        let sizes = groups.map { ($0.key, $0.value, $0.value.reduce(Int64(0)) { $0 + scan.nodes[$1].bytes }) }.filter { $0.2 > 0 }.sorted { ($1.2, $0.0) < ($0.2, $1.0) }
        let folders = sizes.prefix(60).enumerated().map { position, item in
            Folder(id: "\(name)/\(item.0)", name: item.0, origin: origin, bytes: item.2, files: item.1.reduce(0) { $0 + Int(scan.nodes[$1].files) },
                   folders: item.1.reduce(0) { $0 + Int(scan.nodes[$1].folders) }, newest: item.1.map { scan.nodes[$0].newest }.max() ?? 0, symbol: symbol,
                   hue: Self.palette[position % Self.palette.count], tags: item.1.flatMap { tags[scan.path($0)] ?? [] }, movable: movable, note: note, cleanupBytes: 0,
                   node: item.1.max { scan.nodes[$0].bytes < scan.nodes[$1].bytes }.flatMap { FolderKnowledge.isBundle(scan.nodes[$0].name) ? nil : $0 })
        }
        return Place(name: name, symbol: icon, hue: hue, node: nil, bytes: sizes.reduce(0) { $0 + $1.2 }, folders: Array(folders))
    }

    /// App instalado e as pastas dele em Biblioteca somam no mesmo nome.
    private func apps(_ appName: (String) -> String?) -> [String: [Int]] {
        var names: [String: String] = [:], groups: [String: [Int]] = [:]
        let sources = ["/Applications", "\(home)/Applications"] + ["Application Support", "Containers", "Group Containers"].map { "\(home)/Library/\($0)" } + ["/Library/Application Support"]
        for source in sources {
            guard let node = scan.find(source) else { continue }
            for child in scan.children(node).map(Int.init) where scan.nodes[child].bytes > 0 && !scan.nodes[child].name.hasPrefix(".") {
                let name = FolderKnowledge.appName(scan.nodes[child].name, resolve: appName), key = name.lowercased().filter { !$0.isWhitespace }
                names[key] = names[key] ?? name
                groups[names[key]!, default: []].append(child)
            }
        }
        return groups
    }

    private func isInside(_ node: Int, _ ancestor: Int) -> Bool {
        var current = node
        while current > ancestor { current = Int(scan.nodes[current].parent) }
        return current == ancestor
    }

    // MARK: sugestões

    private static func leftovers(_ scan: ScanResult, _ home: Int) -> [(folder: Int, project: Int)] {
        var found: [(Int, Int)] = [], stack: [(node: Int, project: Int)] = [(home, -1)]
        while let (node, project) = stack.popLast() {
            let children = scan.children(node).map(Int.init), names = Set(children.map { scan.nodes[$0].name })
            let current = names.contains(".git") ? node : project
            for child in children {
                let name = scan.nodes[child].name
                if let sibling = regenerable[name], sibling == nil || names.contains(sibling!) { found.append((child, current >= 0 ? current : node)); continue }
                // Biblioteca e pastas escondidas são dos apps
                if node == home, name == "Library" || name.hasPrefix(".") { continue }
                if name == ".git" || FolderKnowledge.isBundle(name) { continue }
                stack.append((child, current))
            }
        }
        return found
    }

    private mutating func makeSuggestions(_ homeNode: Int, _ leftovers: [(folder: Int, project: Int)], _ now: Date) {
        func total(_ list: [Int]) -> Int64 { list.reduce(0) { $0 + scan.nodes[$1].bytes } }
        let skip = Set(leftovers.map(\.folder)), limit = Int64(now.timeIntervalSince1970) - 90 * 86400
        let grouped = Dictionary(grouping: leftovers, by: \.project)
        func lastUse(_ project: Int) -> Int64 { scan.children(project).map(Int.init).filter { !skip.contains($0) }.map { scan.nodes[$0].newest }.max() ?? 0 }
        for (id, title, isOld) in [("sobras-paradas", "Sobras de projetos parados", true), ("sobras-em-uso", "Sobras de projetos em uso", false)] {
            let projects = grouped.filter { (lastUse($0.key) < limit) == isOld }, folders = projects.values.flatMap { $0.map(\.folder) }
            guard total(folders) > 1_000_000 else { continue }
            let names = projects.keys.sorted { lastUse($0) > lastUse($1) }.map { scan.nodes[$0].name }
            suggestions.append(Suggestion(id: id, kind: .trash, title: title,
                                          reason: "Compilação e dependências de \(names.prefix(3).joined(separator: ", "))\(names.count > 3 ? " e mais \(names.count - 3)" : ""). Dá para gerar de novo",
                                          changes: folders.map { ChangeRequest(source: scan.path($0), bytes: scan.nodes[$0].bytes) }))
        }
        if let downloads = scan.child(homeNode, "Downloads") {
            let loose = scan.files.filter { Int($0.folder) == downloads && !LooseFileSorter.isIgnored($0.name) }
            for (kind, title, reason, minimum) in [(LooseFileSorter.Kind.installer, "Instaladores em Downloads", "Depois de instalar o app, não precisam ficar", Int64(1)),
                                                   (.archive, "Compactados grandes em Downloads", "Confira se já foram abertos antes de remover", 200_000_000)] {
                let list = loose.filter { LooseFileSorter.kind($0.name) == kind && $0.bytes >= minimum }
                guard !list.isEmpty else { continue }
                suggestions.append(Suggestion(id: kind.rawValue, kind: .trash, title: title, reason: reason,
                                              changes: list.map { ChangeRequest(source: scan.path(downloads) + "/" + $0.name, modified: $0.modified, bytes: $0.bytes) }))
            }
        }
        if let caches = scan.find("\(home)/Library/Caches") {
            // os da Apple são do sistema: ficam
            let list = scan.children(caches).map(Int.init).filter { !scan.nodes[$0].name.hasPrefix("com.apple.") && scan.nodes[$0].bytes > 1_000_000 }.sorted { scan.nodes[$0].bytes > scan.nodes[$1].bytes }
            if total(list) > 50_000_000 {
                suggestions.append(Suggestion(id: "caches", kind: .trash, title: "Caches de aplicativos", reason: "Os apps criam de novo. Os que estiverem abertos são pulados",
                                              changes: list.map { ChangeRequest(source: scan.path($0), bytes: scan.nodes[$0].bytes) }))
            }
        }
        suggestions.sort { $0.bytes > $1.bytes }
    }

    /// Arquivos grandes e antigos da pessoa. O que está dentro de app, projeto ou biblioteca fica de fora.
    private mutating func makeOldFiles(_ now: Date, _ lastUse: (String) -> Int64?) {
        let limit = Int64(now.timeIntervalSince1970) - 180 * 86400, downloads = places.first { $0.name == "Downloads" }?.node
        var folders: [Int32: Bool] = [:], big: [ChangeRequest] = [], old: [ChangeRequest] = []
        for file in scan.files where !file.isCloudOnly && !LooseFileSorter.isIgnored(file.name) {
            let isInDownloads = downloads == Int(file.folder), isBig = file.bytes >= Self.bigFile
            guard isBig || isInDownloads else { continue }
            let isPersonal = folders[file.folder] ?? isPersonal(Int(file.folder))
            folders[file.folder] = isPersonal
            guard isPersonal else { continue }
            let path = scan.path(Int(file.folder)) + "/" + file.name, isOld = file.modified < limit
            // só pergunta a data de uso quando ela pode mudar a resposta ou aparece na tela
            guard isBig || isOld else { continue }
            let used = max(file.modified, lastUse(path) ?? 0)
            if isBig { bigFiles.append(DiskItem(path: path, isFolder: false, bytes: file.bytes, modified: used)) }
            guard used < limit else { continue }
            let kind = LooseFileSorter.kind(file.name), change = ChangeRequest(source: path, modified: file.modified, bytes: file.bytes)
            // instaladores e compactados grandes já têm a própria sugestão
            if isInDownloads { if kind != .installer, !(kind == .archive && file.bytes >= 200_000_000) { old.append(change) } } else { big.append(change) }
        }
        bigFiles.sort { $0.bytes > $1.bytes }
        for (id, title, reason, list) in [(Suggestion.bigID, "Arquivos grandes sem uso", "100 MB ou mais, sem abrir nem mudar há mais de 6 meses", big),
                                          (Suggestion.oldID, "Arquivos antigos em Downloads", "Sem abrir nem mudar há mais de 6 meses", old)] where !list.isEmpty {
            suggestions.append(Suggestion(id: id, kind: .trash, title: title, reason: reason, changes: list.sorted { $0.bytes > $1.bytes }))
        }
    }

    /// Pasta da pessoa em um lugar principal, sem app, projeto, biblioteca ou pasta escondida no caminho.
    private func isPersonal(_ folder: Int) -> Bool {
        let roots = Set(places.compactMap(\.node))
        var current = folder
        while !roots.contains(current) {
            guard current > 0 else { return false }
            let name = scan.nodes[current].name
            if name.hasPrefix(".") || Self.isRegenerable(name) || !FolderKnowledge.facts(name: name, isProject: scan.child(current, ".git") != nil, symbol: "").movable { return false }
            current = Int(scan.nodes[current].parent)
        }
        return true
    }

    // MARK: organizar, maiores, dúvidas e perfil

    private mutating func makeGroups(_ homeNode: Int) {
        let nodes = Dictionary(uniqueKeysWithValues: places.compactMap { place in place.node.map { (place.name, $0) } })
        for place in places {
            var list: [OrganizeGroup] = []
            if let node = place.node {
                list = LooseFileSorter.groups(scan.files.filter { Int($0.folder) == node && !$0.isCloudOnly }, place: place.name, folder: scan.path(node), path: { nodes[$0].map(scan.path) }) { destination, folder in
                    nodes[destination].map { scan.child($0, folder) != nil } ?? false
                }
            }
            list += place.folders.filter { !$0.movable && $0.id.last != "/" }.prefix(place.node == nil ? 8 : 6).map {
                OrganizeGroup(id: $0.id, name: $0.name, count: $0.files, bytes: $0.bytes, symbol: $0.symbol, hue: $0.hue, destination: nil, targets: [], isLocked: true, decision: .keep)
            }
            groups[place.name] = list
        }
    }

    private mutating func makeHeaviest() {
        var items: [(String, Int64, String?)] = []
        for place in places {
            if ["Apps", "Documentos"].contains(place.name) { items += place.folders.map { ($0.name, $0.bytes, place.name) } } else { items.append((place.name, place.bytes, place.name)) }
        }
        var names = Set<String>()
        let top = items.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.filter { names.insert($0.0).inserted }.prefix(7)
        heaviest = top.enumerated().map { HeavyItem(name: $1.0, bytes: $1.1, hue: [.blue, .violet, .pink, .orange, .teal, .yellow, .sky][$0], place: $1.2) }
    }

    /// dados de apps da Apple no iCloud, que a pessoa nunca vê no Finder
    private func isAppleInternal(_ path: String) -> Bool { path.contains("/Mobile Documents/com~apple~") && !path.contains("com~apple~CloudDocs") }

    private mutating func makeDoubts(_ homeNode: Int, _ now: Date) {
        let usual: Set = ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public", "Applications", "Sites", "Creative Cloud Files"]
        for child in scan.children(homeNode).map(Int.init) where !usual.contains(scan.nodes[child].name) && !scan.nodes[child].name.hasPrefix(".") {
            let item = scan.nodes[child]
            doubts.append(Doubt(id: scan.path(child), problem: .unknown, name: item.name,
                                clue: "\(ByteText.size(item.bytes)), \(item.files == 1 ? "1 arquivo" : "\(ByteText.count(Int(item.files))) arquivos"), última mudança \(ByteText.ago(item.newest, now: now))", bytes: item.bytes))
        }
        let nodes = Set(places.compactMap(\.node))
        for file in scan.files where nodes.contains(Int(file.folder)) && !LooseFileSorter.isIgnored(file.name) && LooseFileSorter.kind(file.name) == .unknown {
            let ending = (file.name as NSString).pathExtension
            doubts.append(Doubt(id: scan.path(Int(file.folder)) + "/" + file.name, problem: .unknown, name: file.name,
                                clue: "\(ByteText.size(file.bytes)), \(ending.isEmpty ? "sem tipo" : "tipo .\(ending) que eu não conheço"), modificado \(ByteText.ago(file.modified, now: now))", bytes: file.bytes))
        }
        doubts = Array(doubts.sorted { $0.bytes > $1.bytes }.prefix(12))
        let skipped = scan.problems.filter { $0.reason == .skipped }.count
        if skipped > 0 {
            doubts.append(Doubt(id: "sem-acesso", problem: .noPermission, name: "\(skipped) pastas protegidas pelo macOS", clue: "Ficaram fora da conta porque falta o Acesso Total ao Disco", bytes: 0))
        }
        // sem a permissão, o aviso acima já diz tudo
        if skipped == 0 { for problem in scan.problems.filter({ $0.reason == .denied && isInside(Int($0.folder), homeNode) }).prefix(5) {
            doubts.append(Doubt(id: scan.path(Int(problem.folder)), problem: .noPermission, name: scan.nodes[Int(problem.folder)].name, clue: "O macOS não deixou ler esta pasta", bytes: 0))
        } }
        let cloud = scan.problems.filter { $0.reason == .cloudOnly && isInside(Int($0.folder), homeNode) && !isAppleInternal(scan.path(Int($0.folder))) }
        for problem in cloud.prefix(4) {
            doubts.append(Doubt(id: scan.path(Int(problem.folder)), problem: .cloudOnly, name: scan.nodes[Int(problem.folder)].name, clue: "Está só na nuvem. O app não baixa nada por conta própria", bytes: 0))
        }
    }

    private mutating func makeProfiles(_ homeNode: Int) {
        let apps = Set(places.first { $0.name == "Apps" }?.folders.map { $0.name.lowercased() } ?? [])
        func has(_ names: String...) -> Bool { names.contains { name in apps.contains { $0.contains(name) } } }
        let projects = places.filter { $0.node != nil }.contains { place in
            place.folders.contains { folder in folder.node.map { node in scan.child(node, ".git") != nil || scan.children(node).contains { scan.child(Int($0), ".git") != nil } } ?? false }
        }
        if projects { profiles.append(Profile(name: "Programador", symbol: "chevron.left.forwardslash.chevron.right", hue: .blue)) }
        if has("davinci", "final cut", "premiere", "blackmagic") { profiles.append(Profile(name: "Edição de vídeo", symbol: "film.fill", hue: .pink)) }
        if places.contains(where: { $0.folders.contains { ["Goodnotes", "Faculdade", "Escola"].contains($0.name) } }) { profiles.append(Profile(name: "Estudante", symbol: "book.fill", hue: .yellow)) }
        if has("steam", "epic games", "paradox") { profiles.append(Profile(name: "Jogos", symbol: "gamecontroller.fill", hue: .violet)) }
    }
}
