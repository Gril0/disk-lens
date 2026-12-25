import DiskLensCore
import SwiftUI

extension ChangeKind {
    var title: String {
        switch self {
        case .move: "Mover"
        case .tag: "Tag"
        case .trash: "Lixeira"
        }
    }
    var look: (symbol: String, hue: Hue, soft: Color, text: Color) {
        switch self {
        case .move: ("folder.fill", .blue, Theme.blueSoft, Theme.link)
        case .tag: ("tag.fill", .violet, Theme.violetSoft, Theme.violetText)
        case .trash: ("trash.fill", .ember, Theme.orangeSoft, Theme.orangeText)
        }
    }
}

struct ReviewView: View {
    /// sugestão que já aparece aberta
    var opened: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let chosen = model.chosen
        Page(title: "Revisar", subtitle: "Nada vem marcado. Escolha tudo ou item por item, confira e só então aprove") {
            Button { model.open(.history) } label: { Label("Histórico", systemImage: "clock.arrow.circlepath") }.buttonStyle(Pill(kind: .soft(Theme.card, Theme.text)))
        } content: {
            if model.suggestions.isEmpty {
                Card {
                    VStack(spacing: 12) {
                        Tile(symbol: "checkmark", hue: .teal, size: 56)
                        Text("Nada para revisar").title(22)
                        Text("Não encontrei sobras, instaladores nem arquivos soltos.").detail(14)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(minHeight: 420)
            } else {
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 12) {
                        ForEach($model.suggestions) { $item in
                            if !model.isCovered(item) { SuggestionRow(item: $item, isOpen: item.id == opened) }
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Vai para a Lixeira").detail()
                            Text(ByteText.size(chosen.filter { $0.kind == .trash }.flatMap(\.selected).reduce(0) { $0 + $1.bytes })).title(38)
                        }
                        line("Arquivos para mover", chosen.filter { $0.kind == .move }.reduce(0) { $0 + $1.selected.count })
                        line("Itens com tag nova", chosen.filter { $0.kind == .tag }.reduce(0) { $0 + $1.selected.count })
                        Button(chosen.isEmpty ? "Marque o que quer mudar" : "Conferir \(ByteText.count(chosen.reduce(0) { $0 + $1.selected.count }, "item", "itens"))") { model.prepareApproval() }
                            .buttonStyle(Pill(height: 48, wide: true)).disabled(chosen.isEmpty || model.working != nil)
                        Button("Mostrar os marcados no Finder") { AppModel.reveal(chosen.flatMap(\.selected).map(\.source)) }
                            .buttonStyle(Pill(kind: .plain, wide: true)).disabled(chosen.isEmpty)
                        Text("Antes de mudar, o app confere cada item e mostra a lista. O espaço só volta quando você esvaziar a Lixeira.").detail().fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 340).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func line(_ name: String, _ value: Int) -> some View {
        HStack { Text(name).detail(14); Spacer(); Text(ByteText.count(value)).font(.system(size: 14, weight: .bold)) }
    }
}
