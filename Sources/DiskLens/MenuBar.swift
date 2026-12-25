import AppKit
import DiskLensCore
import SwiftUI

/// Ícone perto do Wi-Fi: estado do disco e atalhos, sem ocupar o Dock.
@MainActor
final class MenuBarController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()

    init(model: AppModel, openWindow: @escaping () -> Void) {
        super.init()
        let image = NSImage(systemSymbolName: "circle.circle.fill", accessibilityDescription: "Disk Lens")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.target = self
        item.button?.action = #selector(toggle)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MenuBarView { [weak self] screen in
            self?.popover.performClose(nil)
            if let screen { model.open(screen) }
            openWindow()
        }.environment(model))
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}

struct MenuBarView: View {
    let open: (Screen?) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Rings(used: model.usedShare, cleanup: model.cleanupShare, organized: model.organizedShare, size: 74, line: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ByteText.size(model.estimate?.freeBytes ?? 0)) livres").title(18)
                    if model.isScanning { Text("Analisando…").detail() } else if let report = model.report {
                        Text("Até \(ByteText.size(report.cleanupBytes)) para revisar").detail()
                    } else { Text("Abra para analisar o disco").detail() }
                }
            }
            Divider()
            automatic
            VStack(spacing: 4) {
                row(.review, model.report == nil ? "Revisar sugestões" : ByteText.count(model.shownSuggestions, "sugestão para revisar", "sugestões para revisar"))
                row(.doubts, model.report == nil ? "Itens para explicar" : ByteText.count(model.openDoubts, "item para você explicar", "itens para você explicar"))
                row(.history, "Histórico")
                if let release = model.updates.release {
                    Button { model.updates.isShowing = true; open(nil) } label: {
                        HStack(spacing: 10) {
                            Tile(symbol: "arrow.down.circle.fill", hue: .blue, size: 26)
                            Text("Atualizar para \(release.version.description)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
                            Spacer()
                        }
                        .padding(.vertical, 4).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button("Abrir Disk Lens") { open(nil) }.buttonStyle(Pill(height: 36, wide: true))
                Button("Encerrar") { NSApp.terminate(nil) }.buttonStyle(Pill(kind: .plain, height: 36))
            }
        }
        .padding(16).frame(width: 330).foregroundStyle(Theme.text)
    }

    private var automatic: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Funções automáticas").font(.system(size: 14, weight: .semibold))
                Spacer()
                if !model.rules.list.isEmpty {
                    Button(model.rules.isPaused ? "Retomar" : "Pausar") { model.pauseRules(!model.rules.isPaused) }
                        .buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link), height: 28))
                }
            }
            if model.rules.list.isEmpty {
                Text("Nenhuma regra ligada. Ligue em Explorar › Organizar.").detail().fixedSize(horizontal: false, vertical: true)
            } else if model.rules.isPaused {
                Text("Pausadas. O que chegar agora é arrumado quando você retomar.").detail().fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.rules.list) { rule in
                    let moved = model.movedToday(rule.place)
                    HStack {
                        Text(rule.place).font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(moved == 0 ? "Nada novo hoje" : ByteText.count(moved, "arquivo hoje", "arquivos hoje")).detail()
                    }
                }
                if !model.filesInUse.isEmpty {
                    Text(model.filesInUse.count == 1 ? "\((model.filesInUse[0] as NSString).lastPathComponent) parece em uso. Movo depois." : "\(model.filesInUse.count) arquivos parecem em uso. Movo depois.").detail().lineLimit(2)
                }
                if let problem = model.ruleProblem { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.orangeText).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    private func row(_ screen: Screen, _ text: String) -> some View {
        Button { open(screen) } label: {
            HStack(spacing: 10) {
                Tile(symbol: screen.symbol, hue: screen.hue, size: 26)
                Text(text).font(.system(size: 13, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary)
            }
            .padding(.vertical, 4).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
