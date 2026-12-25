import DiskLensCore
import SwiftUI

struct OrganizeList: View {
    let place: String
    @Environment(AppModel.self) private var model

    var body: some View {
        Card(spacing: 6) {
            HStack(spacing: 12) {
                Text("Organizar \(place)").title(20)
                Spacer()
                Text("Separa por nome e tipo, sem abrir arquivos").detail()
            }
            .padding(.bottom, 6)
            if (model.groups[place] ?? []).isEmpty { Text("Nada solto aqui. Este lugar já está em ordem.").detail(14).padding(.vertical, 20) }
            ForEach(model.groups[place] ?? []) { group in
                Divider()
                HStack(spacing: 12) {
                    Tile(symbol: group.symbol, hue: group.hue, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(group.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                        Text("\(ByteText.count(group.count)) \(group.count == 1 ? "item" : "itens"), \(ByteText.size(group.bytes))").detail()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(target(group).0).font(.system(size: 14, weight: .semibold))
                        Text(target(group).1).detail().lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if group.isLocked {
                        Image(systemName: "lock.fill").foregroundStyle(Theme.orangeText).frame(width: 216).help("Pasta criada por app: não sai do lugar")
                    } else {
                        Segments(options: group.options.map { ($0, title($0)) }, selection: decision(group.id), height: 32, wide: true, tint: tint).frame(width: 216)
                    }
                }
                .frame(minHeight: 50)
            }
        }
    }

    private func decision(_ id: String) -> Binding<Decision> {
        Binding { model.groups[place]?.first { $0.id == id }?.decision ?? .keep } set: { value in
            model.decide(place, id, value)
        }
    }

    private func title(_ decision: Decision) -> String {
        switch decision {
        case .move: "Mover"
        case .keep: "Deixar"
        case .trash: "Lixeira"
        }
    }

    private func tint(_ decision: Decision) -> (Color, Color) {
        switch decision {
        case .move: (Theme.action, .white)
        case .keep: (Theme.secondary, Theme.card)
        case .trash: (Hue.ember.color, Hue.ember.ink)
        }
    }

    private func target(_ group: OrganizeGroup) -> (String, String) {
        if group.isLocked { return ("Fica no lugar", "Pasta de app, só recebe tag") }
        switch group.decision {
        case .move: return (group.destination ?? place, group.targets.map(\.folder).formatted(.list(type: .and).locale(Locale(identifier: "pt_BR"))))
        case .keep: return ("Fica em \(place)", "Você decide depois")
        case .trash: return ("Lixeira", "Dá para reverter")
        }
    }
}

struct OrganizeResult: View {
    let place: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let summary = OrganizeSummary(model.groups[place] ?? [])
        Card {
            Text("Como vai ficar").title()
            ForEach(summary.destinations) { destination in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        if let place = model.places.first(where: { $0.name == destination.place }) { Tile(symbol: place.symbol, hue: place.hue, size: 26) }
                        Text(destination.place).font(.system(size: 14, weight: .bold))
                        Spacer()
                        Text(ByteText.count(destination.count)).font(.system(size: 13, weight: .bold))
                    }
                    ForEach(destination.targets, id: \.folder) { target in
                        HStack(spacing: 8) {
                            Text(target.folder).font(.system(size: 13))
                            if target.isNew { Badge(text: "nova", background: Theme.blueSoft, color: Theme.link) }
                            Spacer()
                            Text(ByteText.count(target.count)).detail()
                        }
                        .padding(.leading, 36)
                    }
                }
            }
            if summary.destinations.isEmpty {
                Text("Nada para mover aqui.").detail(14).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Repetir sozinho aqui").font(.system(size: 14, weight: .semibold))
                    Text("Em construção").detail()
                }
                Spacer()
                Toggle("Repetir sozinho em \(place)", isOn: .constant(false)).toggleStyle(.switch).labelsHidden().disabled(true)
            }
            Text(summary.text).detail()
            Button("Revisar") { model.reviewOrganize(place) }.buttonStyle(Pill(wide: true)).disabled(summary.isEmpty)
        }
    }
}
