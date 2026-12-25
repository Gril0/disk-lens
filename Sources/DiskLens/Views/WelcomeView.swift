import DiskLensCore
import SwiftUI

/// Primeira abertura: o que é, a permissão que importa e o que roda em segundo plano.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State var step = 0
    @State private var startsWithMac = LoginItem.isInstalledCopy // já vem marcado, e a pessoa pode desmarcar aqui

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)
            Group {
                switch step {
                case 0: hello
                case 1: permission
                default: background
                }
            }
            .frame(width: 620)
            Spacer(minLength: 24)
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { Capsule().fill($0 == step ? Theme.action : Theme.track).frame(width: $0 == step ? 26 : 8, height: 8) }
            }
            .accessibilityElement().accessibilityLabel("Passo \(step + 1) de 3")
            HStack(spacing: 12) {
                if step > 0 { Button("Voltar") { step -= 1 }.buttonStyle(Pill(kind: .plain, height: 46)) }
                Button(next) { if step < 2 { step += 1 } else { finish() } }.buttonStyle(Pill(height: 46)).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 22).padding(.bottom, 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // a permissão é dada nos Ajustes: confere de tempos em tempos enquanto este passo está na tela
        .task(id: step) {
            while step == 1, !Task.isCancelled { model.refreshAccess(); try? await Task.sleep(for: .seconds(1.5)) }
        }
    }

    private var next: String {
        switch step {
        case 0: "Começar"
        case 1: model.access == .granted ? "Continuar" : "Continuar sem liberar"
        default: "Abrir o Disk Lens"
        }
    }

    private func finish() {
        if LoginItem.isInstalledCopy, startsWithMac != LoginItem.isOn { LoginItem.set(startsWithMac) }
        model.isOnboarded = true
        model.startScan()
    }

    private var hello: some View {
        VStack(spacing: 26) {
            Rings(used: 0.7, cleanup: 0.3, organized: 0.5, size: 210, line: 21).accessibilityHidden(true)
            heading("Boas-vindas ao Disk Lens", "Veja o que ocupa o seu Mac, limpe com segurança e deixe tudo no lugar.")
            VStack(spacing: 12) {
                point("magnifyingglass", .teal, "Analisa neste Mac", "O mapa do seu disco não sai daqui.")
                point("hand.raised.fill", .blue, "Nada muda sem você aprovar", "Cada mudança aparece antes de acontecer.")
                point("arrow.uturn.backward", .violet, "Dá para voltar atrás", "O histórico guarda tudo e reverte.")
            }
        }
    }

    private var permission: some View {
        VStack(spacing: 24) {
            Tile(symbol: model.access == .granted ? "checkmark" : "lock.open.fill", hue: model.access == .granted ? .teal : .ember, size: 92)
            heading("Libere o Acesso Total ao Disco", "Sem ele, o macOS esconde várias pastas, e a análise fica incompleta. O Mac não deixa pedir com um botão: é você que liga, nos Ajustes.")
            Card(spacing: 12) {
                stepLine(1, "Abra os Ajustes pelo botão abaixo")
                stepLine(2, "Ache Disk Lens na lista e ligue a chave")
                stepLine(3, "Se o Mac pedir, encerre e abra o app de novo")
                HStack {
                    Label(status.0, systemImage: status.1).font(.system(size: 14, weight: .semibold)).foregroundStyle(status.2)
                    Spacer()
                    if model.access != .granted { Button("Abrir Ajustes") { AppModel.openPrivacySettings() }.buttonStyle(Pill()) }
                }
                .padding(.top, 4)
            }
            .fixedSize(horizontal: false, vertical: true)
            Text("Sem liberar, o app funciona nas pastas comuns e avisa o que ficou de fora.").detail(14)
        }
    }

    private var status: (String, String, Color) {
        switch model.access {
        case .granted: ("Acesso liberado", "checkmark.circle.fill", Theme.good)
        case .denied: ("Ainda não liberado", "lock.fill", Theme.orangeText)
        case .unknown: ("Não deu para conferir", "questionmark.circle", Theme.secondary)
        }
    }

    private var background: some View {
        VStack(spacing: 24) {
            Tile(symbol: "menubar.arrow.up.rectangle", hue: .blue, size: 92)
            heading("Fica lá em cima, perto do Wi-Fi", "O ícone na barra de menus cuida das funções automáticas. O Dock só mostra o Disk Lens enquanto a janela está aberta.")
            Card(spacing: 14) {
                Toggle(isOn: $startsWithMac) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Abrir junto com o Mac").font(.system(size: 15, weight: .semibold))
                        Text(LoginItem.isInstalledCopy ? "Só o ícone, sem abrir janela" : "Disponível depois de instalar com ./build.sh --install").detail()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch).disabled(!LoginItem.isInstalledCopy)
                Divider()
                Text("Nenhuma regra automática vem ligada. Você aprova uma por uma, em Explorar › Organizar.").detail().fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 34, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 16)).foregroundStyle(Theme.secondary).lineSpacing(3)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private func point(_ symbol: String, _ hue: Hue, _ name: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Tile(symbol: symbol, hue: hue, size: 40)
            VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 15, weight: .semibold)); Text(detail).detail(14) }
            Spacer()
        }
        .padding(12).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private func stepLine(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(number)").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.link).frame(width: 26, height: 26).background(Theme.blueSoft, in: .circle)
            Text(text).font(.system(size: 15))
        }
    }
}
