import DiskLensCore
import SwiftUI

/// Espaço usado, o que dá para liberar e o que já está organizado.
struct Rings: View {
    let used: Double, cleanup: Double, organized: Double
    var size: CGFloat = 230
    var line: CGFloat = 23

    private var rings: [(value: Double, from: Color, to: Color)] {
        [(used, Color(0x19C8FF, 0x19C8FF), Color(0x0A5BFF, 0x0A5BFF)), (cleanup, Color(0xFFB01F, 0xFFB01F), Color(0xFF4B1F, 0xFF4B1F)),
         (organized, Color(0xFF4FB0, 0xFF4FB0), Color(0x8A3CFF, 0x8A3CFF))]
    }

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { index in
                let ring = rings[index]
                ZStack {
                    Circle().stroke(ring.to.opacity(0.16), lineWidth: line)
                    Circle().trim(from: 0, to: min(1, ring.value))
                        .stroke(LinearGradient(colors: [ring.from, ring.to], startPoint: .topLeading, endPoint: .bottomTrailing),
                                style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(line / 2 + CGFloat(index) * line * 1.17)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement().accessibilityLabel("\(Int(used * 100))% do disco usado, \(Int(cleanup * 100))% disso para revisar, \(Int(organized * 100))% das pastas com tag")
    }
}

/// Círculos com área proporcional ao peso, encostados uns nos outros.
struct Bubbles: View {
    struct Spot { let item: HeavyItem, x: Double, y: Double, radius: Double }
    let spots: [Spot], width: Double, height: Double
    let open: (HeavyItem) -> Void

    init(_ items: [HeavyItem], open: @escaping (HeavyItem) -> Void) {
        self.open = open
        // o conjunto ocupa sempre a mesma área, seja o disco grande ou pequeno; o mínimo deixa os menores clicáveis
        let scale = (36_000 / (.pi * Double(max(1, items.reduce(0) { $0 + $1.bytes })))).squareRoot()
        var placed: [Spot] = []
        for item in items {
            let radius = max(14, scale * Double(item.bytes).squareRoot())
            guard !placed.isEmpty else { placed.append(Spot(item: item, x: 0, y: 0, radius: radius)); continue }
            var best: (score: Double, x: Double, y: Double)?
            for near in placed {
                for degree in stride(from: 0.0, to: 360, by: 3) {
                    let reach = near.radius + radius + 5, angle = degree * .pi / 180
                    let x = near.x + reach * cos(angle), y = near.y + reach * sin(angle)
                    guard placed.allSatisfy({ hypot(x - $0.x, y - $0.y) >= $0.radius + radius + 4.9 }) else { continue }
                    let score = hypot(x / 1.55, y)
                    if best == nil || score < best!.score { best = (score, x, y) }
                }
            }
            if let best { placed.append(Spot(item: item, x: best.x, y: best.y, radius: radius)) }
        }
        let left = placed.map { $0.x - $0.radius }.min() ?? 0, top = placed.map { $0.y - $0.radius }.min() ?? 0
        spots = placed.map { Spot(item: $0.item, x: $0.x - left, y: $0.y - top, radius: $0.radius) }
        width = spots.map { $0.x + $0.radius }.max() ?? 1
        height = spots.map { $0.y + $0.radius }.max() ?? 1
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(spots, id: \.item.id) { spot in
                Button { open(spot.item) } label: {
                    VStack(spacing: 0) {
                        if spot.radius >= 40, spot.item.name.count <= Int(spot.radius / 4) {
                            Text(spot.item.name).font(.system(size: max(12, min(16, spot.radius / 4.6)), weight: .bold))
                            Text(ByteText.size(spot.item.bytes)).font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .foregroundStyle(spot.item.hue.ink).frame(width: spot.radius * 2, height: spot.radius * 2)
                    .background(spot.item.hue.color, in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain).offset(x: spot.x - spot.radius, y: spot.y - spot.radius)
                .help("\(spot.item.name), \(ByteText.size(spot.item.bytes))")
                .accessibilityLabel("\(spot.item.name), \(ByteText.size(spot.item.bytes))")
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

struct OverviewView: View {
    let report: DiskReport
    @Environment(AppModel.self) private var model

    var body: some View {
        Page(title: "Visão geral", subtitle: "\(ByteText.count(report.estimate.items)) itens, analisados em \(report.scan.seconds.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR")))) s") {
            Button(model.isScanning ? "Analisando…" : "Analisar de novo") { model.startScan(); model.open(.analysis) }.buttonStyle(Pill(kind: .soft(Theme.card, Theme.text)))
            Button { model.open(.chat) } label: { Label("Perguntar à IA", systemImage: "bubble.left") }.buttonStyle(Pill())
        } content: {
            HStack(spacing: 20) {
                Card {
                    Text("Seu disco").title()
                    HStack(spacing: 24) {
                        Rings(used: model.usedShare, cleanup: model.cleanupShare, organized: model.organizedShare)
                        VStack(alignment: .leading, spacing: 14) {
                            legend(.azure, ByteText.size(report.estimate.usedBytes), "Espaço usado", "\(Int(model.usedShare * 100))% de \(ByteText.size(report.estimate.totalBytes))")
                            legend(.ember, ByteText.size(report.cleanupBytes), "Para revisar", "pode ir para a Lixeira")
                            legend(.violet, "\(Int(model.organizedShare * 100))%", "Organizado", "\(report.taggedFolders) de \(report.totalFolders) pastas com tag")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Card {
                    HStack {
                        Text("O que mais pesa").title()
                        Spacer()
                        Button("Ver tudo") { model.open(.explore) }.buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.link)
                    }
                    Bubbles(report.heaviest) { item in
                        if let place = item.place { model.place = place }
                        model.isOrganizing = false
                        model.open(.explore)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 6) {
                        ForEach(report.heaviest) { item in
                            HStack(spacing: 7) {
                                Circle().fill(item.hue.color).frame(width: 10, height: 10)
                                Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(ByteText.size(item.bytes)).detail().monospacedDigit().fixedSize()
                            }
                        }
                    }
                    Text("Todo o resto soma \(ByteText.size(report.otherBytes)): sistema, itens menores e pastas sem leitura.").detail().fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recomendado para você").title(20)
                    Text("O app sugere, você decide. Nada muda sem aprovação.").detail()
                }
                Spacer()
                if !report.profiles.isEmpty { Text("Seu estilo de uso").detail() }
                ForEach(report.profiles) { profile($0) }
            }
            if model.suggestions.isEmpty {
                Card { Text("Nada para sugerir por enquanto. Seu disco está em ordem.").detail(15) }.fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 16) { ForEach(model.suggestions.prefix(4)) { advice($0) } }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func legend(_ hue: Hue, _ value: String, _ name: String, _ note: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(hue.color).frame(width: 12, height: 12).padding(.top, 9)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).title(24)
                Text(name).font(.system(size: 14, weight: .semibold))
                Text(note).detail()
            }
        }
        .fixedSize()
    }

    private func profile(_ item: Profile) -> some View {
        HStack(spacing: 8) {
            Tile(symbol: item.symbol, hue: item.hue, size: 26)
            Text(item.name).font(.system(size: 13, weight: .semibold))
        }
        .padding(.leading, 6).padding(.trailing, 14).frame(height: 36).background(Theme.card, in: .capsule)
    }

    private func advice(_ item: Suggestion) -> some View {
        Card(spacing: 12, padding: 18) {
            HStack(spacing: 10) {
                Tile(symbol: item.kind.look.symbol, hue: item.kind.look.hue, size: 36)
                Text(item.kind == .trash ? "Limpeza" : item.kind == .move ? "Organização" : "Tags").font(.system(size: 13, weight: .bold)).foregroundStyle(item.kind.look.text)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.gain).title(25)
                Text(item.title).font(.system(size: 15, weight: .semibold))
                Text(item.reason).detail()
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Revisar") { model.open(.review) }.buttonStyle(Pill(kind: .soft(item.kind.look.soft, item.kind.look.text), wide: true))
        }
    }
}

extension Suggestion {
    var gain: String { kind == .trash ? ByteText.size(bytes) : kind == .tag ? (count == 1 ? "1 item" : "\(ByteText.count(count)) itens") : count == 1 ? "1 arquivo" : "\(ByteText.count(count)) arquivos" }
}
