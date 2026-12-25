import DiskLensCore
import SwiftUI

struct ExploreView: View {
    let report: DiskReport
    @Environment(AppModel.self) private var model
    /// pastas abertas dentro do lugar, da mais externa para a mais interna
    @State private var trail: [Folder] = []
    @State private var selected: String?
    @State var search = ""
    /// fica guardada entre uma abertura e outra
    @AppStorage("ordemDoExplorar") private var order = FolderOrder.size

    private var place: Place { report.places.first { $0.name == model.place } ?? report.places[0] }
    private var folders: [Folder] { order.sort(trail.last?.node.map { report.folders(in: $0) } ?? place.folders) }
    private var query: String { search.trimmingCharacters(in: .whitespaces) }
    private var folder: Folder? { folders.first { $0.id == selected } ?? folders.first }

    var body: some View {
        @Bindable var model = model
        Page(title: "Explorar", subtitle: "O que há em cada lugar, quem criou e o que dá para fazer") {
            SearchField(text: $search)
            Segments(options: [(false, "Ver"), (true, "Organizar")], selection: $model.isOrganizing, height: 36)
        } content: {
            HStack(spacing: 10) { ForEach(report.places) { placeButton($0) } }
            HStack(alignment: .top, spacing: 20) {
                if !query.isEmpty {
                    SearchResults(text: query, report: report, open: open)
                } else if model.isOrganizing {
                    OrganizeList(place: place.name)
                    OrganizeResult(place: place.name).frame(width: 326)
                } else {
                    list
                    detail.frame(width: 326)
                }
            }
            .frame(maxHeight: .infinity)
        }
        // a busca leva direto a uma pasta de outro lugar: aí o caminho já está certo
        .onChange(of: model.place) { if let first = trail.first, place.folders.contains(where: { $0.id == first.id }) { return }; trail = []; selected = nil }
    }

    /// Abre o lugar da pasta achada, com ela escolhida na lista.
    private func open(_ path: String) {
        guard let found = report.trail(to: path), let last = found.folders.last else { return }
        search = ""
        model.isOrganizing = false
        trail = Array(found.folders.dropLast())
        selected = last.id
        model.place = found.place
    }

    private func placeButton(_ item: Place) -> some View {
        let on = item.name == place.name
        return Button { search = ""; trail = []; selected = nil; model.place = item.name } label: {
            VStack(alignment: .leading, spacing: 9) {
                Tile(symbol: item.symbol, hue: item.hue)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(ByteText.size(item.bytes)).font(.system(size: 13))
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(on ? .white : Theme.text)
            .background(on ? Theme.action : Theme.card, in: .rect(cornerRadius: 20, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var list: some View {
        Card {
            HStack(spacing: 6) {
                Button(place.name) { trail = []; selected = nil }.buttonStyle(.plain).title(trail.isEmpty ? 20 : 15)
                ForEach(trail.indices, id: \.self) { index in
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary)
                    Button(trail[index].name) { trail = Array(trail[...index]); selected = nil }.buttonStyle(.plain).title(index == trail.count - 1 ? 20 : 15).lineLimit(1)
                }
                Spacer()
                Text(ByteText.size(trail.last?.bytes ?? place.bytes)).font(.system(size: 15, weight: .bold)).fixedSize()
            }
            if folders.isEmpty {
                Text(trail.isEmpty ? "Nada aqui." : "Só há arquivos nesta pasta, sem subpastas.").detail(14).padding(.vertical, 24)
            } else {
                HStack(spacing: 6) {
                    Text(ByteText.count(folders.count, "pasta", "pastas")).detail()
                    Spacer()
                    Picker("Ordenar por", selection: $order) { ForEach(FolderOrder.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.menu).fixedSize()
                }
                SplitBar(parts: folders.prefix(12).map { (Double($0.bytes), $0.hue.color) })
                LazyVStack(spacing: 0) { ForEach(folders.prefix(80)) { row($0) } }
                if folders.count > 80 { Text("Mais \(folders.count - 80) pastas. Use a busca para achar uma delas").detail() }
            }
        }
    }

    private func row(_ item: Folder) -> some View {
        let on = item.id == folder?.id
        return HStack(spacing: 4) {
            Button { selected = item.id } label: {
                HStack(spacing: 12) {
                    Tile(symbol: item.symbol, hue: item.hue, size: 34)
                    VStack(alignment: .leading, spacing: 1) { Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1); Text(item.origin).detail() }
                    Spacer(minLength: 8)
                    VStack(alignment: .leading, spacing: 1) { ForEach(item.tags.prefix(2), id: \.self) { TagLabel(name: $0) } }
                    Text(ByteText.size(item.bytes)).font(.system(size: 14, weight: .semibold)).monospacedDigit().frame(width: 74, alignment: .trailing)
                }
                .padding(.leading, 10).frame(minHeight: 52).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            Button { trail.append(item); selected = nil } label: {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 36, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).opacity(item.node != nil && item.folders > 0 ? 1 : 0).disabled(item.node == nil || item.folders == 0)
            .help("Abrir \(item.name)").accessibilityLabel("Abrir \(item.name)")
        }
        .background(on ? Theme.soft : .clear, in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func path(_ folder: Folder) -> String? { folder.node.map { report.scan.path($0) } ?? (folder.id.hasPrefix("/") ? folder.id : nil) }

    @ViewBuilder private var detail: some View {
        if let folder {
            Card(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.origin).detail()
                    Text(folder.name).title(22).lineLimit(2)
                    Text(ByteText.size(folder.bytes)).title(33)
                    Text("\(ByteText.count(folder.files, "arquivo", "arquivos")), \(ByteText.count(folder.folders, "subpasta", "subpastas"))").detail()
                    Text("Última mudança \(ByteText.ago(folder.newest))").detail()
                }
                VStack(alignment: .leading, spacing: 3) {
                    Label(folder.movable ? "Pode ser organizada" : "Fica no lugar", systemImage: folder.movable ? "checkmark.circle.fill" : "lock.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(folder.movable ? Theme.good : Theme.orangeText)
                    Text(folder.note).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(folder.movable ? Theme.soft : Theme.orangeSoft, in: .rect(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Tags").font(.system(size: 14, weight: .bold))
                        Spacer()
                        if let path = path(folder), model.canTag(path) { TagPicker(path: path, current: folder.tags) }
                    }
                    if folder.tags.isEmpty { Text("Nenhuma tag ainda").detail() }
                    ForEach(folder.tags.prefix(4), id: \.self) { TagLabel(name: $0) }
                }
                if folder.cleanupBytes > 1_000_000 {
                    Divider()
                    Text("Dá para gerar de novo").font(.system(size: 14, weight: .bold))
                    Text("\(ByteText.size(folder.cleanupBytes)) de compilação e dependências").detail(14)
                    Button("Revisar limpeza") { model.open(.review) }.buttonStyle(Pill(wide: true))
                }
                Spacer(minLength: 0)
                if let node = folder.node { Button("Mostrar no Finder") { AppModel.reveal([report.scan.path(node)]) }.buttonStyle(Pill(kind: .plain, wide: true)) }
                else if folder.id.hasPrefix("/") { Button("Mostrar no Finder") { AppModel.reveal([folder.id]) }.buttonStyle(Pill(kind: .plain, wide: true)) }
                if place.node != nil { Button("Organizar \(place.name)") { model.isOrganizing = true }.buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link), wide: true)) }
            }
        } else { Card { Text("Escolha uma pasta").detail(14) } }
    }
}
