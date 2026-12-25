import DiskLensCore
import SwiftUI

struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
            TextField("Buscar pasta ou arquivo", text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary) }.buttonStyle(.plain).help("Limpar a busca").accessibilityLabel("Limpar a busca")
            }
        }
        .font(.system(size: 14)).padding(.horizontal, 14).frame(width: 250, height: 42).background(Theme.card, in: .capsule)
    }
}

/// O que a busca achou em todos os lugares, com o caminho e o espaço que ocupa.
struct SearchResults: View {
    let text: String, report: DiskReport
    /// leva até a pasta em Explorar
    let open: (String) -> Void
    @State private var hits: [DiskItem]?

    var body: some View {
        Card {
            HStack {
                Text("Busca por \"\(text)\"").title(20).lineLimit(1)
                Spacer()
                if let hits { Text(hits.count >= 200 ? "200 maiores" : ByteText.count(hits.count, "item", "itens")).font(.system(size: 14, weight: .bold)) } else { ProgressView().controlSize(.small) }
            }
            if let hits {
                if hits.isEmpty { Text("Nada com este nome nos seus lugares. Arquivos novos podem demorar um pouco para aparecer.").detail(14).padding(.vertical, 24) }
                LazyVStack(spacing: 0) { ForEach(hits) { hit in Divider(); row(hit) } }
            }
        }
        // espera a pessoa parar de digitar
        .task(id: text) {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let text = text, report = report
            let found = await Task.detached(priority: .userInitiated) { FileSearch.find(text, report) }.value
            if !Task.isCancelled { hits = found }
        }
    }

    private func row(_ hit: DiskItem) -> some View {
        let kind = LooseFileSorter.kind(hit.name), look = kind == .unknown ? (symbol: "doc.fill", hue: Hue.gray) : LooseFileSorter.look(kind)
        return HStack(spacing: 12) {
            Tile(symbol: hit.isFolder ? "folder.fill" : look.symbol, hue: hit.isFolder ? .blue : look.hue, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(hit.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text((hit.path as NSString).deletingLastPathComponent.short).detail().lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if hit.isFolder, report.trail(to: hit.path) != nil { Button("Abrir") { open(hit.path) }.buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link), height: 32)).fixedSize() }
            Text(ByteText.ago(hit.modified)).detail().frame(width: 100, alignment: .trailing)
            Text(ByteText.size(hit.bytes)).font(.system(size: 14, weight: .semibold)).monospacedDigit().frame(width: 80, alignment: .trailing)
            Button("Mostrar") { AppModel.reveal([hit.path]) }.buttonStyle(Pill(kind: .plain, height: 32)).fixedSize().help("Mostrar no Finder")
        }
        .frame(minHeight: 54)
    }
}
