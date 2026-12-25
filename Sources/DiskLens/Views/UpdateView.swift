import DiskLensCore
import SwiftUI

struct UpdateView: View {
    static let page = URL(string: "https://github.com/Gril0/disk-lens/releases")!
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var updates = model.updates
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Tile(symbol: "arrow.down.circle.fill", hue: .blue, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(updates.release.map { "Disk Lens \($0.version.description)" } ?? "Atualizações").title(22)
                    Text("Você está usando a \(AppInfo.version)").detail(14)
                }
            }
            if let release = updates.release {
                ScrollView { Text(Self.plain(release.notes)).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
                    .frame(height: 210).background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
                Text("O app confere se a versão nova foi feita por quem fez esta, troca e abre de novo. A antiga vai para a Lixeira.").detail().fixedSize(horizontal: false, vertical: true)
            }
            switch updates.state {
            case .checking: HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Procurando…").detail(14) }
            case let .installing(step): HStack(spacing: 10) { ProgressView().controlSize(.small); Text(step).detail(14) }
            case let .failed(text): Label(text, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orangeText).fixedSize(horizontal: false, vertical: true)
            case .current: Label("Você já tem a versão mais nova.", systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.good)
            case .idle: EmptyView()
            }
            Toggle(isOn: $updates.checksAlone) {
                VStack(alignment: .leading, spacing: 1) { Text("Procurar uma vez por dia").font(.system(size: 14, weight: .semibold)); Text("Consulta a página do Disk Lens no GitHub. Nada sobre você é enviado.").detail() }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            HStack(spacing: 10) {
                Link("Ver no GitHub", destination: updates.release?.page ?? Self.page).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.link)
                Spacer()
                Button(updates.release == nil ? "Fechar" : "Depois") { dismiss() }.buttonStyle(Pill(kind: .plain)).keyboardShortcut(.cancelAction).disabled(updates.isInstalling)
                if updates.release == nil { Button("Procurar agora") { Task { await updates.check(isAsked: true) } }.buttonStyle(Pill()).disabled(updates.state == .checking) }
                else { Button("Atualizar e reabrir") { updates.install() }.buttonStyle(Pill()).disabled(updates.isInstalling || model.isBusy).help(model.isBusy ? "Espere a mudança ou a análise terminar" : "") }
            }
        }
        .padding(24).frame(width: 520).foregroundStyle(Theme.text).background(Theme.background)
        .interactiveDismissDisabled(updates.isInstalling)
    }

    /// As notas são escritas para o GitHub: aqui ficam só o texto e as listas.
    static func plain(_ text: String) -> String {
        let visible = text.components(separatedBy: "<details>")[0]
        return visible.components(separatedBy: "\n").map { line in
            var line = line.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if line.hasPrefix("#") { line = line.drop { $0 == "#" || $0 == " " }.uppercased() }
            return line.hasPrefix("- ") ? "• " + line.dropFirst(2) : line
        }
        .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
