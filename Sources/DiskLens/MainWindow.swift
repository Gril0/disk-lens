import AppKit
import SwiftUI

/// A janela completa. Enquanto ela está aberta o app aparece no Dock; ao fechar, volta a ser só o ícone da barra de menus.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    func show() {
        NSApp.setActivationPolicy(.regular)
        let window = window ?? make()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        model.windowOpened()
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Disk Lens"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 1120, height: 720)
        window.contentView = NSHostingView(rootView: RootView().environment(model))
        window.delegate = self
        if !window.setFrameUsingName("principal") { window.center() }
        window.setFrameAutosaveName("principal")
        return window
    }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }
    func windowDidBecomeKey(_ notification: Notification) {
        model.refreshAccess()
        // a pessoa pode ter mudado uma tag ou um arquivo de lugar no Finder
        Task { await model.refreshFromFinder() }
    }
}
