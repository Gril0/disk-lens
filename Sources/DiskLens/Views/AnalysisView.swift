import DiskLensCore
import SwiftUI

struct AnalysisView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page(title: "Análise", subtitle: "Do mais rápido ao mais profundo, só lendo") {
            if model.isScanning { Button { model.cancelScan() } label: { Label("Parar", systemImage: "stop.fill") }.buttonStyle(Pill(kind: .soft(Theme.card, Theme.text))) }
            else { Button { model.startScan() } label: { Label(model.report == nil ? "Analisar" : "Analisar de novo", systemImage: "arrow.clockwise") }.buttonStyle(Pill()) }
        } content: {
            Card {
                HStack(spacing: 34) {
                    ScanRing()
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(headline).title(22)
                            Text(detail).detail(14).lineLimit(1).truncationMode(.middle)
                        }
                        HStack(spacing: 0) {
                            fact(ByteText.count(model.estimate?.items ?? 0), "itens no disco")
                            fact(ByteText.size(model.estimate?.usedBytes ?? 0), "em uso")
                            fact(model.estimate?.effort ?? "–", "esforço estimado")
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 20) {
                Card(spacing: 4) {
                    Text("Níveis de análise").title()
                    level("checkmark", .teal, "Estimativa", "Total de itens e espaço, sem abrir pastas", "Pronto", Theme.good)
                    Divider()
                    level("map.fill", .blue, "Mapa", "Peso, arquivos e subpastas de cada pasta", model.isScanning ? "Em andamento" : done ? "Pronto" : "Parado", done && !model.isScanning ? Theme.good : Theme.link)
                    Divider()
                    level("square.grid.2x2.fill", .orange, "Detalhe", "Sobras de projetos, instaladores e caches", done ? "Pronto" : "A seguir", done ? Theme.good : Theme.secondary)
                    Divider()
                    level("scope", .violet, "Profundo", "Duplicados e conteúdo, só onde você escolher", "Em construção", Theme.secondary)
                }
                Card {
                    Text("Cobertura").title()
                    if let report = model.report {
                        line("Itens lidos", ByteText.count(Int(report.scan.nodes[0].files) + Int(report.scan.nodes[0].folders)))
                        line("Espaço mapeado", ByteText.size(report.scan.nodes[0].bytes))
                        line("Tempo", "\(report.scan.seconds.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR")))) s")
                        line("Pastas do sistema sem leitura", ByteText.count(count(.denied)))
                        line("Pastas só na nuvem", ByteText.count(count(.cloudOnly)))
                        if count(.skipped) > 0 {
                            line("Pastas protegidas fora da conta", ByteText.count(count(.skipped)))
                            Button("Liberar o acesso ao disco") { AppModel.openPrivacySettings() }.buttonStyle(Pill(wide: true))
                        }
                        Text("O espaço mapeado é menor que o usado: o sistema do Mac, cópias internas e pastas sem leitura ficam de fora.").detail().fixedSize(horizontal: false, vertical: true)
                    } else { Text("Aparece quando a análise terminar.").detail(14) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var done: Bool { model.report != nil }
    private var headline: String { model.isScanning ? "Mapeando o disco" : done ? "Mapa pronto" : "Pronto para analisar" }
    private var detail: String {
        if let progress = model.progress { return "\(ByteText.count(progress.items)) itens · \(progress.folder.isEmpty ? "começando" : progress.folder)" }
        if let date = model.scannedAt { return "Analisado às \(date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "pt_BR"))))" }
        return "Nada é movido nem apagado"
    }

    private func count(_ reason: ScanResult.Problem.Reason) -> Int { model.report?.scan.problems.filter { $0.reason == reason }.count ?? 0 }

    private func line(_ name: String, _ value: String) -> some View {
        HStack { Text(name).detail(14); Spacer(); Text(value).font(.system(size: 14, weight: .bold)).monospacedDigit() }
    }

    private func fact(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) { Text(value).title(22); Text(name).detail() }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func level(_ symbol: String, _ hue: Hue, _ name: String, _ detail: String, _ state: String, _ color: Color) -> some View {
        HStack(spacing: 14) {
            Tile(symbol: symbol, hue: hue, size: 38)
            VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 15, weight: .semibold)); Text(detail).detail() }
            Spacer(minLength: 8)
            Text(state).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).fixedSize()
        }
        .padding(.vertical, 10)
    }
}
