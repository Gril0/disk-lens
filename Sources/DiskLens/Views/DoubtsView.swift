import DiskLensCore
import SwiftUI

/// "/Users/ana/Downloads/x" vira "~/Downloads/x"
private func shown(_ path: String) -> String { path.hasPrefix("/") ? (path as NSString).abbreviatingWithTildeInPath : "" }

/// O app pergunta em vez de adivinhar: itens que não reconheceu e o que não conseguiu ler.
struct DoubtsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Page(title: "Dúvidas", subtitle: "O que eu não entendi ou não consegui ler. Me explica?") {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if model.doubts.isEmpty { Text("Nenhuma dúvida. Reconheci tudo o que encontrei.").detail(15).padding(.vertical, 40) }
                if model.doubts.contains(where: { $0.problem == .unknown }) { Text("Não reconheci").title(18) }
                ForEach($model.doubts) { $doubt in if doubt.problem == .unknown { UnknownCard(doubt: $doubt) } }
                if model.doubts.contains(where: { $0.problem != .unknown }) { Text("Não consegui ler").title(18).padding(.top, 8) }
                ForEach(model.doubts) { doubt in if doubt.problem != .unknown { blocked(doubt) } }
            }
        }
    }

    private func blocked(_ doubt: Doubt) -> some View {
        HStack(spacing: 14) {
            Tile(symbol: doubt.problem == .noPermission ? "lock.fill" : "icloud.fill", hue: doubt.problem == .noPermission ? .ember : .sky, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(doubt.name).font(.system(size: 16, weight: .bold))
                Text(shown(doubt.id)).detail().lineLimit(1).truncationMode(.middle)
                Text(doubt.clue).font(.system(size: 13))
            }
            Spacer(minLength: 16)
            if doubt.answer != nil {
                Text("Ignorado").detail(14)
            } else {
                if doubt.problem == .noPermission { Button("Liberar nos Ajustes") { AppModel.openPrivacySettings() }.buttonStyle(Pill()) }
                Button("Ignorar") { model.answer(doubt.id, .mine) }.buttonStyle(Pill(kind: .plain))
            }
        }
        .padding(18).background(Theme.card, in: .rect(cornerRadius: 20, style: .continuous))
    }
}

private struct UnknownCard: View {
    @Binding var doubt: Doubt
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Tile(symbol: "questionmark", hue: .yellow, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(doubt.name).font(.system(size: 16, weight: .bold))
                    Text(shown(doubt.id)).detail().lineLimit(1).truncationMode(.middle)
                    Text(doubt.clue).font(.system(size: 13))
                }
                Spacer(minLength: 16)
                if let answer = doubt.answer {
                    VStack(alignment: .trailing, spacing: 2) {
                        Label("Entendi: \(answer.rawValue.prefix(1).lowercased() + answer.rawValue.dropFirst())", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.good)
                        if !doubt.explanation.isEmpty { Text(doubt.explanation).detail() }
                        Button("Mudar resposta") { model.answer(doubt.id, nil) }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
                    }
                }
            }
            if doubt.answer == nil {
                HStack(spacing: 10) {
                    TextField("O que é isto? Explique com as suas palavras", text: $doubt.explanation)
                        .textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 16).frame(height: 42).background(Theme.soft, in: .capsule)
                    Button("Ver") { AppModel.reveal([doubt.id]) }.buttonStyle(Pill(kind: .plain)).fixedSize()
                    ForEach(Doubt.Answer.allCases, id: \.self) { answer in
                        Button(answer.rawValue) { model.answer(doubt.id, answer) }
                            .buttonStyle(Pill(kind: answer == .trash ? .soft(Theme.orangeSoft, Theme.orangeText) : .soft(Theme.blueSoft, Theme.link)))
                            .fixedSize()
                    }
                }
            }
        }
        .padding(18).background(Theme.card, in: .rect(cornerRadius: 20, style: .continuous))
    }
}
