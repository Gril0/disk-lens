import DiskLensCore
import SwiftUI

struct ChatGPTCard: View {
    static let usage = URL(string: "https://chatgpt.com/settings/usage")!
    @Environment(AppModel.self) private var model
    @State private var isLeaving = false

    var body: some View {
        let chat = model.chat
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Tile(symbol: "bubble.left.and.text.bubble.right.fill", hue: .teal, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 10) {
                        Text("ChatGPT").title(18)
                        if chat.status.canUsePlan { Badge(text: "conectado", background: Theme.blueSoft, color: Theme.link) }
                    }
                    Text(chat.status.isSignedIn ? chat.status.email ?? "Conta conectada" : "Entra com a sua conta e usa o seu plano, sem chave. Responde em Conversa e prepara sugestões.")
                        .detail(14).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                action(chat)
            }
            if chat.status.canUsePlan { connected(chat) }
            if let message = chat.message {
                Label(message.text, systemImage: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(message.isError ? Theme.orangeText : Theme.good).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20).background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
        .task { await chat.load() }
        .confirmationDialog("Sair do ChatGPT?", isPresented: $isLeaving) {
            Button("Sair") { chat.signOut() }
            Button("Sair e usar outra conta depois") { chat.signOut(forgetting: true) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("O login é encerrado na OpenAI e apagado das Chaves deste Mac.") }
    }

    @ViewBuilder private func action(_ chat: ChatConnection) -> some View {
        if chat.activity == .signingIn {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Autorize no navegador").detail(14)
                Button("Cancelar") { chat.cancelSignIn() }.buttonStyle(Pill(kind: .plain))
            }
            .fixedSize()
        } else if !chat.status.isSignedIn {
            Button("Continuar com ChatGPT") { chat.startSignIn() }.buttonStyle(Pill(kind: .soft(Color(0x000000, 0xFFFFFF), Color(0xFFFFFF, 0x000000)))).fixedSize().disabled(chat.activity != .idle)
        } else if !chat.status.canUsePlan {
            Button("Permitir usar o plano") { chat.startSignIn(asksAgain: true) }.buttonStyle(Pill()).fixedSize().disabled(chat.activity != .idle)
        } else {
            Button("Sair") { isLeaving = true }.buttonStyle(Pill(kind: .plain)).fixedSize().disabled(chat.activity != .idle)
        }
    }

    private func connected(_ chat: ChatConnection) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Usando o plano do ChatGPT").font(.system(size: 14, weight: .semibold))
                    Link("Gerenciar uso", destination: Self.usage).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
                }
                Spacer()
                if !chat.models.isEmpty {
                    Picker("Modelo", selection: Binding { chat.model?.id ?? "" } set: { chat.modelID = $0 }) { ForEach(chat.models) { Text($0.name).tag($0.id) } }.fixedSize()
                }
                Button(chat.activity == .working ? "Aguarde…" : "Testar conexão") { chat.test() }.buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link))).fixedSize().disabled(chat.activity != .idle)
                    .help("Envia uma frase curta. Nada do seu disco é enviado.")
            }
            Toggle(isOn: Binding { model.suggestsAlone } set: { model.suggestsAlone = $0 }) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sugerir depois da análise").font(.system(size: 14, weight: .semibold))
                    Text(model.suggestsAlone && !model.aloneStatus.isEmpty ? model.aloneStatus : "No máximo uma vez por dia. Envia o resumo de \"O que a IA vê\" sem você perguntar e gasta do seu plano.").detail().fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
        }
    }
}

/// Mostrado uma vez, depois do primeiro login.
struct PlanNoticeView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Tile(symbol: "bubble.left.and.text.bubble.right.fill", hue: .teal, size: 64)
            Text("Você está usando o seu plano do ChatGPT").title(20).multilineTextAlignment(.center)
            Text("Os pedidos de IA do Disk Lens contam no uso do seu plano. Você vê e limita esse uso nos ajustes do ChatGPT.").detail(14).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Entendi") { dismiss() }.buttonStyle(Pill(wide: true)).keyboardShortcut(.defaultAction)
            Link("Gerenciar uso", destination: ChatGPTCard.usage).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
        }
        .padding(28).frame(width: 460).foregroundStyle(Theme.text).background(Theme.background)
    }
}
