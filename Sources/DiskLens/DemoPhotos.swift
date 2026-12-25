#if DEBUG
import AppKit
@testable import DiskLensCore
import SwiftUI

/// Telas para o README, com um Mac inventado: `--demonstracao PASTA`. Nada aqui existe no app que a pessoa instala.
@MainActor
enum DemoPhotos {
    private static let home = "/Users/ana", megabyte: Int64 = 1_000_000

    static func run(_ folder: URL) {
        let model = AppModel(home: home, storePath: NSTemporaryDirectory() + "disk-lens-dev/demonstracao.sqlite", secrets: DevTools.MemoryStore(), defaults: UserDefaults(suiteName: "disk-lens-demo")!, tokens: DevTools.MemoryStore(), port: 0)
        current = model
        Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let (report, tagged) = make()
            model.showDemo(report, tagged)
            await save(Shell(), false, folder, "visao-geral")
            await save(Shell(), true, folder, "visao-geral-escuro")
            model.open(.explore)
            await save(Shell(), false, folder, "explorar")
            model.open(.tags)
            await save(Shell(), true, folder, "tags")
            let id = "organizar-Downloads"
            if let index = model.suggestions.firstIndex(where: { $0.id == id }) {
                var item = model.suggestions.remove(at: index)
                item.isOn = true
                if let last = item.paths.last { item.pick(last, false) }
                model.suggestions.insert(item, at: 1)
            }
            model.open(.review)
            await save(Shell(opened: id), false, folder, "revisar")
            exit(0)
        }
    }

    private static func make() -> (DiskReport, [TaggedItem]) {
        var nodes = [ScanResult.Node(name: "", parent: -1)], files: [ScanResult.File] = []
        let now = Int64(Date.now.timeIntervalSince1970)
        func node(_ path: String) -> Int {
            path.split(separator: "/").map(String.init).reduce(0) { parent, name in
                nodes.firstIndex { Int($0.parent) == parent && $0.name == name } ?? { nodes.append(.init(name: name, parent: Int32(parent))); return nodes.count - 1 }()
            }
        }
        func folder(_ path: String, _ size: Int64, _ count: Int32, days: Int64 = 3) {
            let index = node(path.hasPrefix("/") ? path : home + "/" + path)
            nodes[index].bytes += size * megabyte; nodes[index].files += count; nodes[index].newest = now - days * 86400
        }
        func file(_ path: String, _ size: Int64, days: Int64 = 2) {
            let full = home + "/" + path, parent = node((full as NSString).deletingLastPathComponent)
            nodes[parent].bytes += size * megabyte; nodes[parent].files += 1
            files.append(.init(name: (full as NSString).lastPathComponent, folder: Int32(parent), bytes: size * megabyte, modified: now - days * 86400, isCloudOnly: false))
        }
        for project in ["app-receitas", "site-do-estudio"] { folder("Documents/GitHub/\(project)/.git", 60, 900); folder("Documents/GitHub/\(project)/src", 25, 240) }
        folder("Documents/GitHub/app-receitas/node_modules", 2400, 41_000); folder("Documents/GitHub/site-do-estudio/node_modules", 1900, 36_000)
        folder("Documents/Faculdade", 3200, 420, days: 1); folder("Documents/Faculdade/Cálculo", 640, 88); folder("Documents/Estúdio Lumen", 5800, 312, days: 0); folder("Documents/Estúdio Lumen/Propostas", 420, 36)
        folder("Documents/Recibos", 240, 164, days: 6); folder("Documents/Casa", 610, 93, days: 21)
        folder("Movies/Viagem ao Chile", 18_400, 214, days: 40); folder("Movies/Aniversário da Bia", 9_700, 96, days: 75); folder("Music/GarageBand", 4_100, 58, days: 12)
        folder("Pictures/Fototeca.photoslibrary", 52_000, 38_500, days: 0); folder("Pictures/Capturas de tela", 820, 640, days: 0)
        folder("Library/Application Support/Steam", 46_000, 61_000, days: 4); folder("/Applications/DaVinci Resolve.app", 6_200, 9_100, days: 30); folder("/Applications/Blender.app", 1_300, 4_800, days: 18)
        folder("Library/Caches/Navegador", 1_900, 12_000, days: 0); folder("Library/Caches/Player de música", 1_100, 3_400, days: 0)
        file("Downloads/Nota fiscal notebook.pdf", 1); file("Downloads/Extrato de novembro.pdf", 1); file("Downloads/Prova de cálculo.pdf", 3); file("Downloads/Contrato do estúdio.docx", 2); file("Downloads/aula 07 derivadas.mp4", 480)
        file("Downloads/foto em família.jpg", 6); file("Downloads/entrevista.m4a", 48); file("Downloads/Editor-de-fotos.dmg", 740); file("Downloads/Blender-instalador.dmg", 410)
        let scan = ScanResult(root: "/", nodes: nodes, files: files, problems: [], seconds: 4.2, isCancelled: false)
        func item(_ path: String, _ tags: [String], folder: Bool, days: Double) -> TaggedItem { TaggedItem(path: home + "/" + path, tags: tags, isFolder: folder, lastUse: Date.now.addingTimeInterval(-days * 86400)) }
        let tagged = [item("Documents/Faculdade", ["Faculdade"], folder: true, days: 1), item("Documents/Faculdade/Cálculo/lista 3.pdf", ["Faculdade"], folder: false, days: 0), item("Movies/Aulas/aula 06 limites.mp4", ["Faculdade"], folder: false, days: 5),
                      item("Desktop/resumo de história.docx", ["Faculdade"], folder: false, days: 9), item("Documents/Estúdio Lumen", ["Estúdio Lumen"], folder: true, days: 0), item("Documents/Recibos/Contrato 2026.pdf", ["Estúdio Lumen", "Recibos"], folder: false, days: 14),
                      item("Pictures/Marca nova.png", ["Estúdio Lumen"], folder: false, days: 3), item("Documents/GitHub", ["Código"], folder: true, days: 0), item("Documents/Recibos", ["Recibos"], folder: true, days: 6), item("Movies/Viagem ao Chile", ["Viagens"], folder: true, days: 40)]
        var preferences = TagPreferences()
        preferences.rename([], to: "Estúdio Lumen", topic: "Trabalho", always: true)
        let tags = Dictionary(uniqueKeysWithValues: tagged.map { ($0.path, $0.tags) })
        return (DiskReport(scan: scan, estimate: .init(totalBytes: 494_300 * megabyte, freeBytes: 212_600 * megabyte, items: 1_084_210), home: home, tags: tags, preferences: preferences), tagged)
    }

    /// A tela dentro de uma janela de Mac, com fundo transparente.
    private static func save(_ shell: Shell, _ dark: Bool, _ folder: URL, _ name: String) async {
        let size = CGSize(width: 1280, height: 860), room: CGFloat = 56
        let framed = shell.environment(current!).frame(width: size.width, height: size.height).foregroundStyle(Theme.text).background(Theme.background)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 8) { ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color($0, $0)).frame(width: 12, height: 12) } }.padding(20)
            }
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.14)) }
            .compositingGroup().shadow(color: .black.opacity(0.28), radius: 24, y: 14).padding(room)
        let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: size.width + room * 2, height: size.height + room * 2), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: framed)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        window.close()
    }

    private static var current: AppModel?
}
#endif
