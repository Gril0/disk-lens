import DiskLensCore
import SwiftUI

/// Uma sugestão em Revisar. Abre para escolher item por item e, ao mover, trocar o destino.
struct SuggestionRow: View {
    @Binding var item: Suggestion
    @State var isOpen = false
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Toggle(isOn: $item.isOn) {
                    HStack(spacing: 14) {
                        Tile(symbol: item.kind.look.symbol, hue: item.kind.look.hue, size: 38)
                        VStack(alignment: .leading, spacing: 2) { Text(item.title).font(.system(size: 15, weight: .semibold)); Text(item.reason).detail() }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(gain).font(.system(size: 16, weight: .bold)).lineLimit(1).fixedSize()
                            Badge(text: item.kind.title, background: item.kind.look.soft, color: item.kind.look.text)
                        }
                    }
                    .padding(.leading, 8).contentShape(.rect)
                }
                .toggleStyle(CheckRow())
                if item.kind == .tag { RenameTagButton(suggestion: item) }
                if item.isExtra {
                    Button { model.dismiss(item.id) } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 28, height: 44).contentShape(.rect) }
                        .buttonStyle(.plain).help("Dispensar esta proposta").accessibilityLabel("Dispensar \(item.title)")
                }
                Button { withAnimation(.easeOut(duration: 0.15)) { isOpen.toggle() } } label: {
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.secondary).rotationEffect(.degrees(isOpen ? 180 : 0)).frame(width: 34, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).help(isOpen ? "Fechar a lista" : "Escolher item por item").accessibilityLabel(isOpen ? "Fechar a lista de \(item.title)" : "Escolher itens de \(item.title)")
            }
            .frame(minHeight: 82)
            if isOpen { Divider(); ItemPicker(item: $item).padding(.vertical, 12) }
        }
        .padding(.leading, 18).padding(.trailing, 10)
        .background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous)).opacity(item.isOn || isOpen ? 1 : 0.7)
        .contextMenu { if !item.paths.isEmpty { Button("Mostrar no Finder") { AppModel.reveal(item.paths) } } }
    }

    /// com parte marcada, diz quantos vão
    private var gain: String {
        let picked = item.selected.count
        return picked == 0 || picked == item.count ? item.gain : "\(ByteText.count(picked)) de \(ByteText.count(item.count))"
    }
}

private struct ItemPicker: View {
    @Binding var item: Suggestion
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                let all = item.selected.count == item.count
                Button(all ? "Desmarcar todos" : "Marcar todos") { item.pickOnly(all ? [] : Set(item.paths)) }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
                Spacer()
                Text(item.kind == .move ? "Clique no destino para trocar" : "\(ByteText.count(item.selected.count, "marcado", "marcados"))").detail()
            }
            if item.count > 7 { ScrollView { rows }.frame(height: 7 * (item.changes[0].twin == nil ? 42 : 56)) } else { rows }
        }
        .padding(.trailing, 8)
    }

    private var rows: some View {
        LazyVStack(spacing: 0) {
            ForEach(item.changes, id: \.source) { change in
                HStack(spacing: 12) {
                    Toggle(isOn: Binding { item.isPicked(change.source) } set: { item.pick(change.source, $0) }) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text((change.source as NSString).lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                            Text((change.source as NSString).deletingLastPathComponent.short).detail(11).lineLimit(1).truncationMode(.middle)
                            if let twin = change.twin { Text("Fica: \(twin.path.short)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.good).lineLimit(1).truncationMode(.middle) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(CheckRow())
                    if item.kind == .move { DestinationButton(item: item, change: change) } else { Text(change.tag.map { "recebe \($0)" } ?? (change.twin != nil && change.bytes == 0 ? "não libera espaço" : ByteText.size(change.bytes))).detail().fixedSize() }
                }
                .frame(minHeight: 42)
                .contextMenu { Button("Mostrar no Finder") { AppModel.reveal([change.source]) } }
            }
        }
    }
}

private struct DestinationButton: View {
    let item: Suggestion, change: ChangeRequest
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 6) { Text(model.destination(change)?.text ?? "Escolher").lineLimit(1).truncationMode(.middle); Image(systemName: "pencil").font(.system(size: 11, weight: .bold)) }.frame(maxWidth: 210)
        }
        .buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link), height: 28)).fixedSize()
        .popover(isPresented: $isOpen, arrowEdge: .trailing) { DestinationPicker(item: item, change: change, start: model.destination(change)) { isOpen = false } }
    }
}

/// Escolher outra pasta para um arquivo, ou para todos os marcados.
struct DestinationPicker: View {
    let item: Suggestion, change: ChangeRequest, close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var place: String
    @State private var folder: String

    init(item: Suggestion, change: ChangeRequest, start: Destination?, close: @escaping () -> Void) {
        self.item = item; self.change = change; self.close = close
        _place = State(initialValue: start?.place ?? "Documentos")
        _folder = State(initialValue: start?.folder ?? "")
    }

    private var chosen: Destination? { Destination(place: place, folder: folder) }
    private var others: Set<String> { Set(item.selected.map(\.source)).union([change.source]) }

    var body: some View {
        let names = model.folderNames(place)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Para onde vai").title(17)
                Text((change.source as NSString).lastPathComponent).detail().lineLimit(1).truncationMode(.middle)
            }
            Picker("Lugar", selection: $place) { ForEach(model.places.map(\.name).filter { AutoRule.folders[$0] != nil }, id: \.self) { Text($0) } }.labelsHidden()
            TextField("Nome da pasta", text: $folder).textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 12).frame(height: 34).background(Theme.soft, in: .capsule).onSubmit { use([change.source]) }
            if !folder.isEmpty, chosen == nil {
                Text("Este nome não serve ou é de uma pasta de app.").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.orangeText)
            } else if let chosen, !names.contains(where: { $0.lowercased() == chosen.folder.lowercased() }) { Text("Pasta nova: o app cria ao aprovar.").detail(12) }
            if !names.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(names, id: \.self) { name in
                            Button { folder = name } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "folder.fill").foregroundStyle(Theme.link)
                                    Text(name).lineLimit(1)
                                    Spacer()
                                    if name == folder { Image(systemName: "checkmark").foregroundStyle(Theme.link) }
                                }
                                .font(.system(size: 13, weight: .medium)).frame(minHeight: 28).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: min(CGFloat(names.count), 6) * 28)
            }
            HStack(spacing: 8) {
                if others.count > 1 { Button("Os \(ByteText.count(others.count)) marcados") { use(others) }.buttonStyle(Pill(kind: .plain, height: 34)).disabled(chosen == nil) }
                Spacer(minLength: 0)
                Button("Só este") { use([change.source]) }.buttonStyle(Pill(height: 34)).disabled(chosen == nil)
            }
        }
        .padding(16).frame(width: 290).foregroundStyle(Theme.text)
    }

    private func use(_ paths: Set<String>) {
        guard let chosen else { return }
        model.send(item.id, paths, to: chosen)
        close()
    }
}
