import DiskLensCore
import SwiftUI

struct ChatView: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @FocusState private var isWriting: Bool
    private static let ideas = ["O que mais ocupa espaço?", "O que posso limpar com segurança?", "Arrume os arquivos soltos por assunto", "Sugira tags para as minhas pastas"]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Conversa").font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text("Pergunte sobre o seu disco e receba propostas prontas").detail(14)
                }
                Spacer()
                if !model.conversation.lines.isEmpty { Button("Nova conversa") { model.conversation.clear() }.buttonStyle(Pill(kind: .soft(Theme.card, Theme.text))) }
            }
            HStack(alignment: .top, spacing: 20) {
                if model.chat.status.canUsePlan { talk } else { disconnected }
                DataSharingCard().frame(width: 326).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 24)
        .task { await model.chat.load() }
    }

    private var disconnected: some View {
        Card {
            VStack(spacing: 14) {
                Tile(symbol: "bubble.left.fill", hue: .violet, size: 64)
                Text("Nenhuma IA conectada").title(24)
                Text("Conecte o ChatGPT para perguntar o que ocupa espaço ou pedir para arrumar uma pasta. As propostas chegam em Revisar.").detail(15).multilineTextAlignment(.center).frame(maxWidth: 440)
                Button("Ver conexões") { model.open(.connections) }.buttonStyle(Pill())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var talk: some View {
        VStack(spacing: 12) {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if model.conversation.lines.isEmpty { start }
                        ForEach(model.conversation.lines) { line($0) }
                        if model.conversation.isAnswering, model.conversation.lines.last?.role == .user {
                            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Pensando…").detail(14) }.padding(.leading, 6)
                        }
                        Color.clear.frame(height: 1).id("fim")
                    }
                    .padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: model.conversation.lines.last?.text) { scroll.scrollTo("fim", anchor: .bottom) }
                .onChange(of: model.conversation.lines.count) { withAnimation { scroll.scrollTo("fim", anchor: .bottom) } }
            }
            composer
        }
    }

    private var start: some View {
        VStack(spacing: 16) {
            Tile(symbol: "sparkles", hue: .violet, size: 64)
            Text("O que você quer saber?").title(24)
            VStack(spacing: 10) {
                ForEach(Self.ideas, id: \.self) { idea in
                    Button(idea) { model.ask(idea) }.buttonStyle(Pill(kind: .soft(Theme.violetSoft, Theme.violetText))).disabled(model.briefing == nil)
                }
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 110)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TextField(hint, text: $question, axis: .vertical).textFieldStyle(.plain).font(.system(size: 15)).lineLimit(1...5).focused($isWriting).onSubmit(send)
                    .disabled(model.briefing == nil)
                if model.conversation.isAnswering {
                    Button { model.conversation.stop() } label: { round("stop.fill") }.buttonStyle(.plain).accessibilityLabel("Parar resposta")
                } else {
                    Button(action: send) { round("arrow.up") }.buttonStyle(.plain).accessibilityLabel("Enviar").disabled(!canSend).opacity(canSend ? 1 : 0.4)
                }
            }
            .padding(.leading, 20).padding(6).background(Theme.card, in: .rect(cornerRadius: 26, style: .continuous))
            HStack(spacing: 6) {
                Text("Usando o plano do ChatGPT\(model.chat.model.map { ", \($0.name)" } ?? ""). O resumo do disco vai junto.").detail()
                Link("Gerenciar uso", destination: ChatGPTCard.usage).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
            }
            .padding(.leading, 10)
        }
        .onAppear { isWriting = true }
    }

    private var hint: String {
        if model.report == nil { return "Espere a análise terminar" }
        return model.briefing == nil ? "Ligue ao menos uma opção em \"O que a IA vê\"" : "Pergunte sobre o seu disco"
    }
    private var canSend: Bool { model.briefing != nil && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send() {
        guard canSend, !model.conversation.isAnswering else { return }
        model.ask(question)
        question = ""
    }

    private func round(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).frame(width: 40, height: 40).background(Theme.action, in: .circle).contentShape(.circle)
    }

    @ViewBuilder private func line(_ line: Conversation.Line) -> some View {
        if line.role == .user {
            Text(line.text).font(.system(size: 15)).foregroundStyle(.white).textSelection(.enabled).padding(.horizontal, 17).padding(.vertical, 11)
                .background(Theme.action, in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 60)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if line.isError {
                    Label(line.text, systemImage: "exclamationmark.triangle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.orangeText)
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Array(DiskBriefing.blocks(line.text).enumerated()), id: \.offset) { _, block in
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                if block.isItem { Circle().fill(Hue.violet.color).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }.accessibilityHidden(true) }
                                Text(Self.plain(block.text)).font(.system(size: 15)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.leading, block.isItem ? 4 : 0)
                        }
                    }
                }
                ForEach(line.proposals) { proposal($0) }
            }
            .padding(18).background(Theme.card, in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 6, bottomTrailingRadius: 22, topTrailingRadius: 22, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 40)
        }
    }

    private func proposal(_ item: DiskBriefing.Proposal) -> some View {
        let look = item.kind.look, taken = model.conversation.taken.contains(item.id)
        return HStack(spacing: 12) {
            Tile(symbol: look.symbol, hue: look.hue, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 14, weight: .bold))
                Text(Self.summary(item)).detail()
                if !item.reason.isEmpty { Text(item.reason).detail() }
            }
            Spacer(minLength: 8)
            Button(taken ? "Em Revisar" : "Levar para Revisar") { if taken { model.open(.review) } else { model.take(item) } }.buttonStyle(Pill(kind: taken ? .plain : .primary, height: 38)).fixedSize()
        }
        .padding(12).background(Theme.soft, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private static func summary(_ item: DiskBriefing.Proposal) -> String {
        let count = item.changes.count == 1 ? "1 item" : "\(ByteText.count(item.changes.count)) itens"
        if item.kind == .tag { return "\(count) com a tag \(item.destination ?? "")" }
        return "\(count), \(ByteText.size(item.bytes)) para \(item.destination ?? "a Lixeira")"
    }

    /// Negrito e itálico, sem links: um nome de arquivo malicioso não vira algo para clicar.
    private static func plain(_ text: String) -> AttributedString {
        guard var result = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(text) }
        for run in result.runs where run.link != nil { result[run.range].link = nil }
        return result
    }
}
