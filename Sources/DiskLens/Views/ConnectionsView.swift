import DiskLensCore
import SwiftUI

struct ConnectionsView: View {
    var body: some View {
        Page(title: "Conexões", subtitle: "Quem pode analisar junto com você. O app funciona sem nenhuma") {
            EmptyView()
        } content: {
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 14) {
                    ChatGPTCard()
                    service("sparkles", .ember, "Claude", "Você conversa no app do Claude, pelo plugin. Ele lê a análise e manda propostas para Revisar.", "Instalar plugin")
                    service("server.rack", .violet, "ai-center", "Os seus agentes analisam e mandam propostas para Revisar.", "Conectar")
                }
                DataSharingCard().frame(width: 340).fixedSize(horizontal: false, vertical: true)
            }
            Label("Nenhuma conexão pode aprovar, apagar ou ligar regras. Isso é só com você, aqui no app.", systemImage: "hand.raised.fill").detail(14)
        }
    }

    private func service(_ symbol: String, _ hue: Hue, _ name: String, _ detail: String, _ action: String) -> some View {
        HStack(spacing: 16) {
            Tile(symbol: symbol, hue: hue, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) { Text(name).title(18); Badge(text: "em construção", background: Theme.violetSoft, color: Theme.violetText) }
                Text(detail).detail(14).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            Button(action) {}.buttonStyle(Pill()).fixedSize().disabled(true)
        }
        .padding(20).background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

struct DataSharingCard: View {
    private static let places = ["Documentos", "Downloads", "Mesa", "Vídeos", "Música", "Fotos", "Nuvem", "Apps"]
    @Environment(AppModel.self) private var model
    @State private var isShowing = false

    var body: some View {
        @Bindable var model = model
        Card {
            VStack(alignment: .leading, spacing: 3) { Text("O que a IA vê").title(); Text("Só o que estiver ligado sai do Mac.").detail() }
            option("Nomes de pastas e arquivos", $model.sharesNames)
            option("Tamanhos, tipos e datas", $model.sharesSizes)
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lugares").font(.system(size: 14, weight: .semibold))
                    Text(model.hiddenPlaces.isEmpty ? "Todos" : "Sem \(model.hiddenPlaces.sorted().formatted(.list(type: .and).locale(Locale(identifier: "pt_BR"))))").detail().fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Menu("Escolher") {
                    ForEach(Self.places, id: \.self) { place in
                        Toggle(place, isOn: Binding { !model.hiddenPlaces.contains(place) } set: { if $0 { model.hiddenPlaces.remove(place) } else { model.hiddenPlaces.insert(place) } })
                    }
                }
                .fixedSize()
            }
            Toggle(isOn: .constant(false)) {
                VStack(alignment: .leading, spacing: 1) { Text("Conteúdo dos arquivos").font(.system(size: 14, weight: .semibold)); Text("Nunca é enviado").detail() }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).disabled(true)
            Button("Ver o que é enviado") { isShowing = true }.buttonStyle(Pill(kind: .plain, wide: true)).disabled(model.briefing == nil)
        }
        .sheet(isPresented: $isShowing) { BriefingView(text: model.briefing?.text ?? "") }
    }

    private func option(_ name: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(name).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).frame(minHeight: 34)
    }
}

/// O texto exato que vai para a OpenAI junto com cada pergunta.
struct BriefingView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("O que é enviado").title(22)
            Text("Este resumo vai junto com a sua pergunta e a conversa. Não vão caminhos nem o conteúdo dos arquivos. Se algum nome for sensível, desligue os nomes.").detail(14).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(pretty).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            .background(Theme.card, in: .rect(cornerRadius: 14, style: .continuous))
            HStack { Text("\(ByteText.count(text.count)) caracteres").detail(); Spacer(); Button("Fechar") { dismiss() }.buttonStyle(Pill()).keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 680, height: 600).foregroundStyle(Theme.text).background(Theme.background)
    }

    private var pretty: String {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)), let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return text }
        return String(decoding: data, as: UTF8.self)
    }
}
