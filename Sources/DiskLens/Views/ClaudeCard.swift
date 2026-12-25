import AppKit
import DiskLensCore
import SwiftUI

struct ClaudeCard: View {
    @Environment(AppModel.self) private var model
    @State private var isShowing = false

    var body: some View {
        let bridge = model.bridge
        ConnectionCard(symbol: "sparkles", hue: .ember, name: "Claude", detail: "Você conversa no Claude Code ou no app do Claude, pelo plugin. Ele lê a análise e manda propostas para Revisar.", isOn: bridge.isClaudeOn, problem: bridge.claudeProblem) {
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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Instalar o plugin do Claude").title(22)
                Text("Rode os dois comandos no Terminal, uma vez só. Depois ligue a chave do Claude em Conexões.").detail(14).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Self.commands, id: \.self) { CopyLine(text: $0) }
            Text("O plugin só repassa pedidos para este app. O que ele lê segue \"O que a IA vê\" e vai para a Anthropic, junto com a sua conversa. As propostas chegam desmarcadas em Revisar.").detail().fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button("Fechar") { dismiss() }.buttonStyle(Pill()).keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 540).foregroundStyle(Theme.text).background(Theme.background)
    }
}

/// Texto para copiar com um clique. `secret` esconde na tela, mas copia inteiro.
struct CopyLine: View {
    let text: String
    var secret = false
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
        .padding(.leading, 14).padding(6).background(Theme.card, in: .rect(cornerRadius: 12, style: .continuous))
    }
}
