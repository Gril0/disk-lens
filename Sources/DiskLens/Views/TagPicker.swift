import DiskLensCore
import SwiftUI

/// Escolher ou criar a tag de um item.
struct TagPicker: View {
    let path: String, current: [String]
    @Environment(AppModel.self) private var model
    @State private var isOpen = false
    @State private var name = ""

    var body: some View {
        Button { isOpen = true } label: { Label("Adicionar", systemImage: "plus") }
            .buttonStyle(Pill(kind: .soft(Theme.violetSoft, Theme.violetText), height: 32)).disabled(model.isScanning || model.working != nil)
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Nova tag", text: $name).textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 12).frame(height: 34).background(Theme.soft, in: .capsule).onSubmit { add(name) }
                    ForEach(options, id: \.self) { tag in
                        Button { add(tag) } label: { TagLabel(name: tag).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain)
                    }
                    Text("Vale na hora, no Finder também. Dá para reverter no Histórico.").detail(12).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).frame(width: 230).foregroundStyle(Theme.text)
            }
    }

    private var options: [String] {
        let has = Set(current.map { $0.lowercased() })
        return model.tagNames.filter { !has.contains($0.lowercased()) }.prefix(8).map(\.self)
    }

    private func add(_ tag: String) {
        guard !tag.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isOpen = false
        name = ""
        Task { await model.addTag(tag, to: path) }
    }
}
