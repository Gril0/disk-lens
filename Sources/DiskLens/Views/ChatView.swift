import DiskLensCore
import SwiftUI

struct ChatView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page(title: "Conversa", subtitle: "Pergunte sobre o seu disco e receba propostas prontas") {
            Badge(text: "em construção", background: Theme.violetSoft, color: Theme.violetText)
        } content: {
            HStack(alignment: .top, spacing: 20) {
                Card {
                    VStack(spacing: 14) {
                        Tile(symbol: "bubble.left.fill", hue: .violet, size: 64)
                        Text("Nenhuma IA conectada").title(24)
                        Text("Quando a conexão com o ChatGPT estiver pronta, você vai poder perguntar o que está ocupando espaço ou pedir para arrumar uma pasta. As propostas chegam em Revisar.")
                            .detail(15).multilineTextAlignment(.center).frame(maxWidth: 460)
                        Button("Ver conexões") { model.open(.connections) }.buttonStyle(Pill())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                DataSharingCard().frame(width: 326).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: .infinity)
        }
    }
}
