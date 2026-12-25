import DiskLensCore
import SwiftUI

/// Conexão pela rede, para o ai-center ou outro computador da pessoa.
struct NetworkCard: View {
    @Environment(AppModel.self) private var model
    @State private var isShowing = false

    var body: some View {
        let bridge = model.bridge
        ConnectionCard(symbol: "server.rack", hue: .violet, name: "ai-center", detail: "Os seus agentes, em outro computador da sua rede, leem a análise e mandam propostas para Revisar.", isOn: bridge.isNetworkOn, problem: bridge.networkProblem) {
            Button("Configurar") { isShowing = true }.buttonStyle(Pill(kind: .plain)).fixedSize()
        } set: { on in
            // ligar sempre passa pela tela que diz quem entra e o que fica exposto
            if on { isShowing = true } else { bridge.closeNetwork() }
        }
        .sheet(isPresented: $isShowing) { NetworkSetupView(address: bridge.allowedAddress) }
    }
}

struct NetworkSetupView: View {
    @State var address: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let bridge = model.bridge, peer = PeerAddress(address)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Conectar pela rede").title(22)
                Text("Só o computador deste endereço consegue conectar, e só com o token.").detail(14).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Endereço IP do ai-center").font(.system(size: 14, weight: .semibold))
                TextField("192.168.0.20", text: $address).textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 14).frame(height: 38).background(Theme.card, in: .capsule)
                if !address.isEmpty, peer == nil { Text("Use um IP da sua rede ou da sua VPN. Endereço da internet não serve.").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.orangeText) }
            }
            if bridge.isNetworkOn, let token = bridge.token {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Para colar no ai-center").font(.system(size: 14, weight: .semibold))
                    ForEach(bridge.urls, id: \.self) { CopyLine(text: $0) }
                    CopyLine(text: token, secret: true)
                    Text("Quem tiver o token e estiver nesse endereço lê o que você liberou em \"O que a IA vê\".").detail(12).fixedSize(horizontal: false, vertical: true)
                }
            }
            Label("A conexão não é criptografada. Use só em uma rede sua ou por VPN, como o Tailscale, e desligue em redes públicas.", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orangeText).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                if bridge.isNetworkOn { Button("Trocar token") { bridge.renewToken() }.buttonStyle(Pill(kind: .plain)).help("O token antigo para de funcionar na hora") }
                Spacer()
                Button("Fechar") { dismiss() }.buttonStyle(Pill(kind: .plain)).keyboardShortcut(.cancelAction)
                Button(bridge.isNetworkOn ? "Salvar endereço" : "Ligar") { if let peer { bridge.openNetwork(peer) } }.buttonStyle(Pill()).disabled(peer == nil || (bridge.isNetworkOn && peer?.text == bridge.allowedAddress))
            }
        }
        .padding(24).frame(width: 540).foregroundStyle(Theme.text).background(Theme.background)
    }
}
