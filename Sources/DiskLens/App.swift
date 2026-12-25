import AppKit
import DiskLensCore
import SwiftUI

@main
enum Main {
    @MainActor static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // o Dock só aparece com a janela aberta
        app.mainMenu = MainMenu.make()
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    #if DEBUG
    // as ferramentas de desenvolvimento nunca abrem o histórico de verdade
    let model = CommandLine.arguments.contains { $0.hasPrefix("--") } ? AppModel(storePath: NSTemporaryDirectory() + "disk-lens-dev/\(ProcessInfo.processInfo.processIdentifier).sqlite", secrets: DevTools.MemoryStore(), socketPath: "/tmp/disk-lens-dev-\(ProcessInfo.processInfo.processIdentifier).sock", tokens: DevTools.MemoryStore(), port: 0) : AppModel()
    #else
    let model = AppModel()
    #endif
    private lazy var window = MainWindowController(model: model)
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if DevTools.run(model) { return }
        #endif
        menuBar = MenuBarController(model: model) { [weak self] in self?.showWindow() }
        Notices.shared.start()
        Notices.shared.openHistory = { [weak self] in self?.model.open(.history); self?.showWindow() }
        model.startRules()
        model.bridge.start(model)
        model.updates.start()
        // Ao ligar o Mac, fica só o ícone lá em cima. Aberto pela pessoa, mostra a janela.
        if !LoginItem.launchedAtLogin || !model.isOnboarded { showWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return true }

    /// Fechar a janela não encerra: as funções automáticas continuam pelo ícone da barra de menus.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc func showWindow() { window.show() }
    @objc func showUpdates() {
        showWindow()
        model.updates.isShowing = true
        if model.updates.release == nil { Task { await model.updates.check(isAsked: true) } }
    }
}

@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            item.submenu = menu
            main.addItem(item)
        }
        func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem { NSMenuItem(title: title, action: action, keyEquivalent: key) }
        add("Disk Lens", [item("Sobre o Disk Lens", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), item("Procurar Atualizações…", #selector(AppDelegate.showUpdates), ""), .separator(),
                          item("Ocultar Disk Lens", #selector(NSApplication.hide(_:)), "h"), .separator(),
                          item("Encerrar Disk Lens", #selector(NSApplication.terminate(_:)), "q")])
        // sem o menu Editar, ⌘C, ⌘V e ⌘A não funcionam nos campos de texto
        add("Editar", [item("Desfazer", Selector(("undo:")), "z"), .separator(), item("Recortar", #selector(NSText.cut(_:)), "x"),
                       item("Copiar", #selector(NSText.copy(_:)), "c"), item("Colar", #selector(NSText.paste(_:)), "v"),
                       item("Selecionar Tudo", #selector(NSText.selectAll(_:)), "a")])
        add("Janela", [item("Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Fechar", #selector(NSWindow.performClose(_:)), "w")])
        return main
    }
}
