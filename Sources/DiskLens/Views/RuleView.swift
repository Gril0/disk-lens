import DiskLensCore
import SwiftUI

/// Aprovação de uma regra: vale para um lugar, para os tipos escolhidos e só para o que chegar depois.
struct RuleView: View {
    let place: String
    @Environment(AppModel.self) private var model
    @State private var kinds: Set<LooseFileSorter.Kind>

    init(place: String, kinds: Set<LooseFileSorter.Kind>) {
        self.place = place
        _kinds = State(initialValue: kinds)
    }

    private var isOn: Bool { model.rules[place] != nil }
    private var risksVideo: Bool { !kinds.isDisjoint(with: [.video, .audio]) && model.editsVideo }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Repetir sozinho em \(place)").title(24)
                Text("O app passa a mover sozinho os arquivos que chegarem aqui a partir de agora. O que já está aqui fica como está.").detail(14).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(AutoRule.kinds, id: \.self) { kind in
                    if kind != AutoRule.kinds.first { Divider() }
                    row(kind)
                }
            }
            .padding(.horizontal, 16).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
            if risksVideo {
                Label("Projetos de edição podem perder a ligação com vídeos e áudios movidos. Na dúvida, deixe esses de fora.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orangeText).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                note("clock", "Espera o download terminar e o arquivo ficar 1 minuto sem mudar. Se você abriu para editar, espera você terminar.")
                note("bell", "Avisa quando mover, com botões para abrir ou mostrar no Finder.")
                note("arrow.uturn.backward", "Tudo fica no Histórico, com Reverter. O que você reverter não é movido de novo.")
                note("trash.slash", "Nada vai para a Lixeira. Instaladores, compactados e pastas ficam onde estão.")
                note("menubar.rectangle", "Funciona com a janela fechada. Você pausa pelo ícone perto do Wi-Fi.")
            }
            HStack(spacing: 12) {
                Spacer()
                Button("Cancelar") { model.ruleDraft = nil }.buttonStyle(Pill(kind: .plain)).keyboardShortcut(.cancelAction)
                Button(isOn ? "Aprovar mudança" : "Aprovar e ligar") { model.approveRule(place, kinds) }.buttonStyle(Pill()).disabled(kinds.isEmpty)
            }
        }
        .padding(26).frame(width: 560).foregroundStyle(Theme.text).background(Theme.background)
    }

    private func row(_ kind: LooseFileSorter.Kind) -> some View {
        let look = LooseFileSorter.look(kind), destination = AutoRule.destination(kind) ?? place
        return Toggle(isOn: Binding { kinds.contains(kind) } set: { if $0 { kinds.insert(kind) } else { kinds.remove(kind) } }) {
            HStack(spacing: 12) {
                Tile(symbol: look.symbol, hue: look.hue, size: 30)
                Text(kind.rawValue).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(destination == place ? "Separa em pastas aqui" : "Vai para \(destination)").detail().padding(.trailing, 8)
            }
        }
        .toggleStyle(.switch).frame(minHeight: 44)
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link).frame(width: 20)
            Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Liga e desliga em Explorar › Organizar. Ligar abre a aprovação; desligar vale na hora.
struct RuleSwitch: View {
    let place: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let rule = model.rules[place]
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Repetir sozinho aqui").font(.system(size: 14, weight: .semibold))
                if let rule {
                    Text(model.rules.isPaused ? "Pausado, como todas as regras" : names(rule)).detail().fixedSize(horizontal: false, vertical: true)
                    Button("Mudar os tipos") { model.askRule(place) }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
                } else { Text("Só para arquivos novos").detail() }
            }
            Spacer()
            Toggle("Repetir sozinho em \(place)", isOn: Binding { rule != nil } set: { $0 ? model.askRule(place) : model.turnOffRule(place) }).toggleStyle(.switch).labelsHidden()
        }
    }

    private func names(_ rule: AutoRule) -> String {
        rule.kinds.count == AutoRule.kinds.count ? "Todos os tipos que têm destino" : AutoRule.kinds.filter(rule.kinds.contains).map(\.rawValue).formatted(.list(type: .and).locale(Locale(identifier: "pt_BR")))
    }
}
