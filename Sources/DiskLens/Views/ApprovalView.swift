import DiskLensCore
import SwiftUI

/// Última tela antes de mexer no disco: item por item, com o que será pulado e por quê.
struct ApprovalView: View {
    let preview: ChangePreview
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Confira antes de aprovar").title(24)
                Text("Nada mudou ainda. Tudo o que for feito fica no Histórico, com Reverter.").detail(14)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { ForEach(preview.steps) { step($0) } }.padding(.vertical, 2)
            }
            .frame(maxHeight: .infinity)
            if model.access != .granted, preview.trashBytes > 0 {
                Label("Sem o Acesso Total ao Disco, o app pode não conseguir tirar itens da Lixeira. Nesse caso, use Devolver no Finder.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orangeText).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Text(summary).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("Cancelar") { model.preview = nil }.buttonStyle(Pill(kind: .plain)).keyboardShortcut(.cancelAction)
                Button(preview.count == 1 ? "Aprovar 1 item" : "Aprovar \(ByteText.count(preview.count)) itens") { model.confirm(preview) }.buttonStyle(Pill()).disabled(preview.count == 0)
            }
        }
        .padding(26).frame(width: 720, height: 620).foregroundStyle(Theme.text).background(Theme.background)
    }

    private var summary: String {
        let moves = preview.steps.filter { $0.suggestion.kind == .move }.reduce(0) { $0 + $1.allowed.count }
        var parts: [String] = []
        if moves > 0 { parts.append("\(ByteText.count(moves)) para mover") }
        let tags = preview.steps.filter { $0.suggestion.kind == .tag }.reduce(0) { $0 + $1.allowed.count }
        if tags > 0 { parts.append("\(ByteText.count(tags)) com tag nova") }
        if preview.trashBytes > 0 { parts.append("\(ByteText.size(preview.trashBytes)) para a Lixeira") }
        return parts.isEmpty ? "Nada pode ser mudado agora" : parts.joined(separator: ", ")
    }

    private func step(_ step: ChangePreview.Step) -> some View {
        let look = step.suggestion.kind.look
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Tile(symbol: look.symbol, hue: look.hue, size: 34)
                Text(step.suggestion.title).font(.system(size: 15, weight: .bold))
                Spacer()
                Text(step.suggestion.kind == .trash ? ByteText.size(step.bytes) : ByteText.count(step.allowed.count, step.suggestion.kind == .tag ? "item" : "arquivo", step.suggestion.kind == .tag ? "itens" : "arquivos")).font(.system(size: 14, weight: .bold))
                Badge(text: step.suggestion.kind.title, background: look.soft, color: look.text)
            }
            if let warning = step.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orangeText).fixedSize(horizontal: false, vertical: true)
            }
            ItemLines(lines: step.allowed.map { change in
                (change.source.short, change.tag.map { "recebe a tag \($0)" } ?? change.folder.map { "vai para \($0.short)" } ?? change.twin.map { "fica \($0.path.short)" } ?? ByteText.size(change.bytes))
            }, limit: 6)
            if !step.blocked.isEmpty {
                Text("Vão ficar como estão").font(.system(size: 13, weight: .bold)).padding(.top, 2)
                ItemLines(lines: step.blocked.map { ($0.path.short, $0.reason) }, limit: 4)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

/// Lista de itens que abre inteira quando a pessoa pede.
struct ItemLines: View {
    let lines: [(String, String)], limit: Int
    @State private var isOpen = false

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lines.prefix(isOpen ? lines.count : limit).enumerated()), id: \.offset) { _, line in
                HStack(spacing: 12) {
                    Text(line.0).font(.system(size: 13)).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    Text(line.1).detail().lineLimit(1).truncationMode(.head).frame(maxWidth: 290, alignment: .trailing).fixedSize(horizontal: false, vertical: true)
                }
            }
            if lines.count > limit {
                Button(isOpen ? "Mostrar menos" : "Ver todos os \(ByteText.count(lines.count))") { isOpen.toggle() }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.link)
            }
        }
    }
}

struct WorkingView: View {
    let work: WorkProgress

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            VStack(spacing: 16) {
                Text(work.title).title(20)
                Meter(value: Double(work.done) / Double(max(1, work.total)), color: Theme.action, height: 12)
                Text("\(ByteText.count(work.done)) de \(ByteText.count(work.total))").detail(14).monospacedDigit()
            }
            .padding(28).frame(width: 360).background(Theme.card, in: .rect(cornerRadius: 24, style: .continuous))
        }
        .ignoresSafeArea()
    }
}

extension String {
    /// "/Users/ana/Downloads/x" vira "~/Downloads/x"
    var short: String { (self as NSString).abbreviatingWithTildeInPath }
}
