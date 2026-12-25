import DiskLensCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var kind: ChangeKind?
    @State private var asking: ChangeRecord?

    var body: some View {
        let records = model.history.filter { kind == nil || $0.kind == kind }
        Page(title: "Histórico", subtitle: "Tudo o que mudou, quem pediu e como voltar atrás") {
            Segments(options: [(nil, "Tudo"), (.move, "Movidos"), (.tag, "Tags"), (.trash, "Lixeira")], selection: $kind, height: 36)
        } content: {
            LazyVStack(spacing: 12) {
                ForEach(records) { row($0) }
                if records.isEmpty {
                    VStack(spacing: 12) {
                        Tile(symbol: "clock.arrow.circlepath", hue: .azure, size: 64)
                        Text(model.history.isEmpty ? "Nada mudou ainda" : "Nada deste tipo").title(24)
                        Text("Quando você aprovar uma mudança em Revisar, ela aparece aqui com o botão Reverter.").detail(15).multilineTextAlignment(.center).frame(maxWidth: 440)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 110)
                }
            }
        }
        .confirmationDialog("Reverter \"\(asking?.title ?? "")\"?", isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }, presenting: asking) { record in
            Button("Reverter \(ByteText.count(record.count(.done))) \(record.count(.done) == 1 ? "item" : "itens")") { model.undo(record.id) }
            Button("Cancelar", role: .cancel) {}
        } message: { record in Text(record.kind == .tag ? "Só a tag colocada pelo app sai. As outras tags dos itens continuam." : "Cada item volta para onde estava. Se já houver outro no lugar, ele fica onde está e o app avisa.") }
    }

    private func row(_ record: ChangeRecord) -> some View {
        let done = record.count(.done), undone = record.count(.undone), skipped = record.count(.skipped)
        return HStack(alignment: .top, spacing: 14) {
            Tile(symbol: record.kind.look.symbol, hue: record.kind.look.hue, size: 42)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.title).font(.system(size: 16, weight: .bold))
                    Text("\(record.date.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "pt_BR")))) · \(record.author.rawValue)").detail()
                    Text([done > 0 ? "\(ByteText.count(done)) \(record.kind == .trash ? "na Lixeira" : record.kind == .tag ? "com a tag" : "no lugar novo")" : nil, undone > 0 ? "\(ByteText.count(undone)) de volta" : nil,
                          skipped > 0 ? "\(ByteText.count(skipped)) \(skipped == 1 ? "não mudou" : "não mudaram")" : nil].compactMap(\.self).joined(separator: " · ")).font(.system(size: 13, weight: .semibold))
                }
                ItemLines(lines: record.items.map { ($0.source.short, detail($0, record.kind)) }, limit: 3)
            }
            if record.canUndo {
                Button("Reverter") { asking = record }.buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link))).disabled(model.working != nil).fixedSize()
            } else {
                Label(undone > 0 ? "Revertido" : "Nada mudou", systemImage: undone > 0 ? "arrow.uturn.backward" : "minus.circle")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(undone > 0 ? Theme.good : Theme.secondary).frame(minHeight: 42).fixedSize()
            }
        }
        .padding(18).background(Theme.card, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func detail(_ item: ChangeRecord.Item, _ kind: ChangeKind) -> String {
        switch item.status {
        case .done: item.note.isEmpty ? (kind == .trash ? ByteText.size(item.bytes) : kind == .tag ? "recebeu \(item.tag ?? "a tag")" : "foi para \(((item.result ?? "") as NSString).deletingLastPathComponent.short)") : "Não voltou: \(item.note)"
        case .undone: kind == .tag ? "sem a tag" : "voltou"
        case .skipped: item.note
        case .pending: "em andamento"
        }
    }
}
