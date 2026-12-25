import DiskLensCore
import SwiftUI

/// Trocar o nome de uma tag que ainda não foi criada: para todos os itens ou um por um.
struct TagNamesView: View {
    let suggestion: Suggestion
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var own: [String: String] = [:]
    @State private var always = false

    init(suggestion: Suggestion) {
        self.suggestion = suggestion
        _name = State(initialValue: suggestion.changes.first?.tag ?? "")
    }

    private var isValid: Bool { FinderTag.name(name) != nil && own.values.allSatisfy { $0.isEmpty || FinderTag.name($0) != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nome da tag").title(22)
                Text("Use o nome que faz sentido para você, como o da empresa ou da escola. Nada é criado ainda.").detail(14).fixedSize(horizontal: false, vertical: true)
            }
            field(suggestion.changes.count == 1 ? "Nome da tag" : "Nome para todos", $name).onSubmit(save)
            if let topic = suggestion.topic {
                Toggle(isOn: $always) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Usar sempre no lugar de \(topic)").font(.system(size: 14, weight: .semibold))
                        Text("Desligado, vale só para estes itens.").detail()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
            }
            if suggestion.changes.count > 1 {
                Text("Ou um nome para cada").font(.system(size: 14, weight: .bold))
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(suggestion.paths, id: \.self) { path in
                            HStack(spacing: 12) {
                                Text((path as NSString).lastPathComponent).font(.system(size: 13)).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                                field(name, Binding { own[path] ?? "" } set: { own[path] = $0 }).frame(width: 190)
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
            Text("O app aprende: itens com este nome no título passam a receber esta sugestão.").detail().fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.buttonStyle(Pill(kind: .plain)).keyboardShortcut(.cancelAction)
                Button("Usar este nome", action: save).buttonStyle(Pill()).keyboardShortcut(.defaultAction).disabled(!isValid)
            }
        }
        .padding(24).frame(width: 520).foregroundStyle(Theme.text).background(Theme.background)
    }

    private func field(_ hint: String, _ text: Binding<String>) -> some View {
        TextField(hint, text: text).textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 14).frame(height: 38).background(Theme.card, in: .capsule)
    }

    private func save() {
        guard isValid, let tag = FinderTag.name(name) else { return }
        model.renameTag(suggestion, to: tag, own: own.compactMapValues(FinderTag.name), always: always)
        dismiss()
    }
}

/// Lápis ao lado de uma tag sugerida.
struct RenameTagButton: View {
    let suggestion: Suggestion
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: { Label("Renomear", systemImage: "pencil") }
            .buttonStyle(Pill(kind: .soft(Theme.violetSoft, Theme.violetText), height: 30)).fixedSize()
            .sheet(isPresented: $isOpen) { TagNamesView(suggestion: suggestion) }
    }
}
