import DiskLensCore
import SwiftUI

struct TagsView: View {
    @Environment(AppModel.self) private var model
    @State private var name: String?
    @State private var kind: TaggedItem.Kind?

    private var tags: [(name: String, items: [TaggedItem])] {
        var groups: [String: [TaggedItem]] = [:]
        for item in model.tagged { for tag in item.tags { groups[tag, default: []].append(item) } }
        return groups.map { ($0.key, $0.value.sorted { ($0.lastUse ?? .distantPast) > ($1.lastUse ?? .distantPast) }) }.sorted { ($1.1.count, $0.0) < ($0.1.count, $1.0) }
    }

    var body: some View {
        Page(title: "Tags", subtitle: "Veja por assunto, mesmo com os arquivos em lugares diferentes") {
            EmptyView()
        } content: {
            if !ideas.isEmpty { suggestions }
            if let tag = tags.first(where: { $0.name == name }) ?? tags.first {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 14, alignment: .leading)], alignment: .leading, spacing: 14) {
                    ForEach(tags, id: \.name) { tagButton($0.name, $0.items.count, $0.name == tag.name) }
                }
                list(tag.name, tag.items.filter { kind == nil || $0.kind == kind })
            } else {
                Card {
                    VStack(spacing: 12) {
                        Tile(symbol: "tag.fill", hue: .magenta, size: 64)
                        Text("Nenhuma tag ainda").title(24)
                        Text("Não encontrei arquivos nem pastas com tag neste Mac. \(ideas.isEmpty ? "Escolha uma pasta em Explorar e clique em Adicionar" : "Comece pelas sugestões acima ou por uma pasta em Explorar"). As que você criar no Finder também aparecem aqui.")
                            .detail(15).multilineTextAlignment(.center).frame(maxWidth: 460)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        // com a tela aberta, acompanha o Finder; o Spotlight pode demorar alguns segundos
        .task { while !Task.isCancelled { if NSApp.isActive { await model.refreshTags() }; try? await Task.sleep(for: .seconds(5)) } }
    }

    private var ideas: [Suggestion] { model.suggestions.filter { $0.kind == .tag } }

    private var suggestions: some View {
        HStack(spacing: 16) {
            Tile(symbol: "sparkles", hue: .violet, size: 42)
            VStack(alignment: .leading, spacing: 6) {
                Text(ideas.count == 1 ? "1 tag sugerida pelo assunto" : "\(ideas.count) tags sugeridas pelo assunto").font(.system(size: 16, weight: .bold))
                ForEach(ideas) { idea in
                    HStack(spacing: 10) {
                        TagLabel(name: idea.changes.first?.tag ?? "").frame(width: 110, alignment: .leading)
                        Text(idea.reason).detail().lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        RenameTagButton(suggestion: idea)
                    }
                }
            }
            Button("Escolher em Revisar") { model.open(.review) }.buttonStyle(Pill()).fixedSize()
        }
        .padding(18).background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
    }

    private func list(_ tag: String, _ items: [TaggedItem]) -> some View {
        Card {
            HStack(spacing: 8) {
                Circle().fill(TaggedItem.hue(tag).color).frame(width: 18, height: 18)
                Text(tag).title(22).padding(.trailing, 12)
                filter("Tudo", nil)
                ForEach(TaggedItem.Kind.allCases, id: \.self) { filter($0.rawValue, $0) }
            }
            LazyVStack(spacing: 0) {
                ForEach(items.prefix(200)) { item in
                    Divider()
                    HStack(spacing: 12) {
                        Tile(symbol: look(item.kind).0, hue: look(item.kind).1, size: 34)
                        Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.folder).font(.system(size: 14)).lineLimit(1).frame(width: 180, alignment: .leading)
                        Text(item.lastUse.map { ByteText.ago(Int64($0.timeIntervalSince1970)) } ?? "–").detail(14).frame(width: 110, alignment: .leading)
                        Button("Mostrar") { AppModel.reveal([item.path]) }.buttonStyle(Pill(kind: .plain, height: 32))
                    }
                    .frame(minHeight: 54)
                }
                if items.isEmpty { Text("Nenhum item deste tipo com esta tag.").detail(14).padding(28) }
            }
        }
    }

    private func tagButton(_ tag: String, _ count: Int, _ on: Bool) -> some View {
        let hue = TaggedItem.hue(tag)
        return Button { name = tag; kind = nil } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(tag).font(.system(size: 16, weight: .bold)).lineLimit(1)
                Spacer(minLength: 16)
                Text(ByteText.count(count)).font(.system(size: 27, weight: .bold))
                Text(count == 1 ? "item" : "itens").font(.system(size: 13, weight: .semibold))
            }
            .padding(16).frame(maxWidth: 190, alignment: .leading).frame(height: 122).foregroundStyle(hue.ink).background(hue.color, in: .rect(cornerRadius: 24, style: .continuous))
            .padding(3).overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Theme.text, lineWidth: on ? 3 : 0).padding(-2) }.contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func filter(_ title: String, _ value: TaggedItem.Kind?) -> some View {
        Button(title) { kind = value }.buttonStyle(Pill(kind: kind == value ? .primary : .plain, height: 34)).accessibilityAddTraits(kind == value ? .isSelected : [])
    }

    private func look(_ kind: TaggedItem.Kind) -> (String, Hue) {
        switch kind {
        case .folder: ("folder.fill", .blue)
        case .pdf: ("doc.text.fill", .red)
        case .sheet: ("tablecells.fill", .green)
        case .image: ("photo.fill", .pink)
        case .other: ("doc.fill", .violet)
        }
    }
}
