import DiskLensCore
import SwiftUI

/// Escolher onde a análise profunda pode ler. Nada vem marcado.
struct DeepView: View {
    let report: DiskReport
    @State var options = DeepAnalyzer.Options()
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Análise profunda").title(24)
                Text("O app abre os arquivos só das pastas que você marcar. O conteúdo não sai deste Mac nem fica guardado.").detail(14).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { ForEach(report.places.filter { $0.node != nil }) { place($0) } }.padding(.vertical, 2)
            }
            .frame(maxHeight: .infinity)
            VStack(spacing: 0) {
                option("Procurar cópias iguais", "Compara o conteúdo inteiro, de 10 KB para cima", $options.findsCopies)
                Divider()
                option("Descobrir o assunto pelo texto", "Lê PDFs e textos para sugerir tags", $options.readsText)
            }
            .padding(.horizontal, 16).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
            HStack(spacing: 12) {
                Text(selected == 0 ? "Marque ao menos uma pasta" : ByteText.count(selected, "lugar escolhido", "lugares escolhidos")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("Cancelar") { dismiss() }.buttonStyle(Pill(kind: .plain)).keyboardShortcut(.cancelAction)
                Button("Analisar") { model.startDeep(options); dismiss() }.buttonStyle(Pill()).disabled(options.isEmpty)
            }
        }
        .padding(26).frame(width: 600, height: 660).foregroundStyle(Theme.text).background(Theme.background)
    }

    private var selected: Int { options.folders.count + options.loose.count }

    @ViewBuilder private func place(_ place: Place) -> some View {
        let folders = place.folders.filter(\.movable)
        if !folders.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) { Tile(symbol: place.symbol, hue: place.hue, size: 26); Text(place.name).font(.system(size: 14, weight: .bold)) }.padding(.bottom, 4)
                ForEach(folders) { folder in
                    Toggle(isOn: binding(folder.id)) {
                        HStack { Text(folder.name).font(.system(size: 13, weight: .medium)).lineLimit(1); Spacer(); Text("\(ByteText.count(folder.files, "arquivo", "arquivos")), \(ByteText.size(folder.bytes))").detail() }
                    }
                    .toggleStyle(CheckRow()).frame(minHeight: 32)
                }
            }
            .padding(14).background(Theme.card, in: .rect(cornerRadius: 18, style: .continuous))
        }
    }

    /// "…/Downloads/" é o código dos arquivos soltos do lugar
    private func binding(_ id: String) -> Binding<Bool> {
        let isLoose = id.hasSuffix("/"), path = isLoose ? String(id.dropLast()) : id, list: WritableKeyPath<DeepAnalyzer.Options, Set<String>> = isLoose ? \.loose : \.folders
        return Binding { options[keyPath: list].contains(path) } set: { if $0 { options[keyPath: list].insert(path) } else { options[keyPath: list].remove(path) } }
    }

    private func option(_ name: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 14, weight: .semibold)); Text(detail).detail() }.frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).frame(minHeight: 52)
    }
}

/// Andamento ou resultado, em Análise.
struct DeepCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let progress = model.deepProgress {
            Card(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Análise profunda").title()
                        Text(progress.total > 0 ? "\(progress.step): \(ByteText.count(progress.done)) de \(ByteText.count(progress.total))" : "\(progress.step): \(ByteText.count(progress.done))").detail(14).monospacedDigit()
                    }
                    Spacer()
                    Button { model.cancelDeep() } label: { Label("Parar", systemImage: "stop.fill") }.buttonStyle(Pill(kind: .plain, height: 36)).fixedSize()
                }
                Meter(value: progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0.02, color: Hue.violet.color, height: 10)
            }
        } else if let result = model.deepResult {
            Card(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Análise profunda").title()
                        Text(summary(result)).detail(14).fixedSize(horizontal: false, vertical: true)
                        if let missed = missed(result) { Text(missed).detail() }
                    }
                    Spacer()
                    if model.suggestions.contains(where: { $0.id.hasPrefix("extra-") }) { Button("Ver em Revisar") { model.open(.review) }.buttonStyle(Pill(height: 38)).fixedSize() }
                }
            }
        }
    }

    private func summary(_ result: DeepAnalyzer.Result) -> String {
        let copies = result.copies.reduce(0) { $0 + $1.others.count }
        var parts: [String] = []
        if copies > 0 { parts.append("\(ByteText.count(copies, "arquivo repetido", "arquivos repetidos")), \(ByteText.size(result.freeableBytes)) para liberar") }
        if !result.subjects.isEmpty { parts.append(ByteText.count(result.subjects.count, "assunto encontrado pelo texto", "assuntos encontrados pelo texto")) }
        return "\(ByteText.count(result.files, "arquivo lido", "arquivos lidos")). " + (parts.isEmpty ? "Nada repetido nem assunto claro." : parts.joined(separator: ". ") + ".")
    }

    private func missed(_ result: DeepAnalyzer.Result) -> String? {
        let parts = [result.onlyInCloud > 0 ? "\(ByteText.count(result.onlyInCloud)) só na nuvem, sem baixar" : nil, result.unreadable > 0 ? "\(ByteText.count(result.unreadable)) sem leitura" : nil].compactMap(\.self)
        return parts.isEmpty ? nil : "Ficaram de fora: \(parts.joined(separator: ", "))."
    }
}
