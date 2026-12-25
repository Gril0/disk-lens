import AppKit
import DiskLensCore
import SwiftUI

struct ClaudeCard: View {
    @Environment(AppModel.self) private var model
    @State private var isShowing = false

    var body: some View {
        let bridge = model.bridge
        ConnectionCard(symbol: "sparkles", hue: .ember, name: "Claude", detail: "Você conversa no app do Claude ou no Claude Code. Ele lê a análise e manda propostas para Revisar.", isOn: bridge.isClaudeOn, problem: bridge.claudeProblem) {
            Button("Como instalar") { isShowing = true }.buttonStyle(Pill(kind: .plain)).fixedSize()
        } set: { bridge.setClaude($0) }
        .sheet(isPresented: $isShowing) { ClaudeSetupView() }
    }
}

/// Cartão de uma conexão com chave de ligar.
struct ConnectionCard<Extra: View>: View {
    let symbol: String, hue: Hue, name: String, detail: String, isOn: Bool, problem: String?
    @ViewBuilder let extra: Extra
    let set: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Tile(symbol: symbol, hue: hue, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 10) { Text(name).title(18); if isOn, problem == nil { Badge(text: "ligado", background: Theme.blueSoft, color: Theme.link) } }
                    Text(detail).detail(14).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                extra
                Toggle(name, isOn: Binding { isOn } set: { set($0) }).toggleStyle(.switch).labelsHidden()
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orangeText).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(20).background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

struct ClaudeSetupView: View {
    static let commands = ["claude plugin marketplace add Gril0/disk-lens", "claude plugin install disk-lens@disk-lens"]
    static let download = URL(string: "https://claude.ai/download")!
    /// vai dentro do app instalado; rodando direto do código, não existe
    private static let extensionFile = Bundle.main.url(forResource: "Disk Lens", withExtension: "mcpb")
    private static let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Usar com o Claude").title(22)
            Toggle(isOn: Binding { model.bridge.isClaudeOn } set: { model.bridge.setClaude($0) }) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Deixar o Claude ler a análise").font(.system(size: 14, weight: .semibold))
                    Text("Vale para as duas formas abaixo. Desligada, ele não vê nada.").detail()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).padding(.horizontal, 16).frame(minHeight: 56).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
            section("App do Claude", "Para conversar na aba Chat. O Claude abre e pede para você confirmar a instalação.") {
                if Self.claude == nil {
                    Link("Baixar o app do Claude", destination: Self.download).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.link)
                } else {
                    Button("Adicionar ao Claude") { add() }.buttonStyle(Pill()).disabled(Self.extensionFile == nil)
                }
                if let message { Text(message).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true) }
            }
            section("Claude Code", "Para o Terminal e a aba Code. Rode os dois comandos, uma vez só.") {
                ForEach(Self.commands, id: \.self) { CopyLine(text: $0, background: Theme.soft) }
            }
            Text("O que o Claude lê segue \"O que a IA vê\" e vai para a Anthropic, junto com a sua conversa. As propostas chegam desmarcadas em Revisar.").detail().fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button("Fechar") { dismiss() }.buttonStyle(Pill(kind: .plain)).keyboardShortcut(.cancelAction) }
        }
        .padding(24).frame(width: 560).foregroundStyle(Theme.text).background(Theme.background)
    }

    private func section<Content: View>(_ title: String, _ detail: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) { Text(title).font(.system(size: 15, weight: .bold)); Text(detail).detail().fixedSize(horizontal: false, vertical: true) }
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
    }

    /// Só abre o arquivo no Claude: quem confirma a instalação é a pessoa, lá.
    private func add() {
        guard let file = Self.extensionFile, let claude = Self.claude else { return }
        NSWorkspace.shared.open([file], withApplicationAt: claude, configuration: .init()) { _, error in
            let text = error == nil ? "Confirme no Claude. Depois, comece uma conversa nova." : "O Claude não abriu. Em Ajustes › Extensões, use Instalar extensão e escolha o arquivo que mostrei no Finder."
            Task { @MainActor in
                message = text
                if error != nil { AppModel.reveal([file.path]) }
            }
        }
    }
}

/// Texto para copiar com um clique. `secret` esconde na tela, mas copia inteiro.
struct CopyLine: View {
    let text: String
    var secret = false
    var background = Theme.card
    @State private var isCopied = false

    var body: some View {
        HStack(spacing: 10) {
            Text(secret ? String(repeating: "•", count: 24) : text).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            Button(isCopied ? "Copiado" : "Copiar") {
                let board = NSPasteboard.general
                board.clearContents()
                let item = NSPasteboardItem()
                item.setString(text, forType: .string)
                // gerenciadores de área de transferência não guardam segredos marcados assim
                if secret { item.setString("", forType: .init("org.nspasteboard.ConcealedType")) }
                board.writeObjects([item])
                isCopied = true
                Task { try? await Task.sleep(for: .seconds(2)); isCopied = false }
            }
            .buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link), height: 30)).fixedSize()
        }
        .padding(.leading, 14).padding(6).background(background, in: .rect(cornerRadius: 12, style: .continuous))
    }
}
