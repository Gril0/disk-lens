import DiskLensCore
import SwiftUI

struct ConnectionsView: View {
    var body: some View {
        Page(title: "Conexões", subtitle: "Quem pode analisar junto com você. O app funciona sem nenhuma") {
            EmptyView()
        } content: {
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 14) {
                    service("bubble.left.and.text.bubble.right.fill", .teal, "ChatGPT", "Entra com a sua conta e usa o seu plano, sem chave. Atende a conversa e as sugestões dentro do app.", "Continuar com ChatGPT")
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
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Card {
            VStack(alignment: .leading, spacing: 3) { Text("O que a IA vê").title(); Text("Só o que estiver ligado sai do Mac.").detail() }
            option("Nomes de pastas e arquivos", $model.sharesNames)
            option("Tamanhos, tipos e datas", $model.sharesSizes)
            option("Conteúdo dos arquivos", $model.sharesContent)
        }
    }

    private func option(_ name: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(name).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).frame(minHeight: 34)
    }
}
