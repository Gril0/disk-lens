import DiskLensCore
import SwiftUI

/// Enquanto o primeiro scan não termina.
struct WaitingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 22) {
            ScanRing()
            if let progress = model.progress {
                Text("Analisando o seu disco").title(24)
                Text("\(ByteText.count(progress.items)) itens, \(ByteText.size(progress.bytes))").detail(15).monospacedDigit()
            } else {
                Text("Pronto para analisar").title(24)
                Button("Analisar o disco") { model.startScan() }.buttonStyle(Pill(height: 46))
            }
            Text("Só leitura: nada é movido nem apagado.").detail(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ScanRing: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let total = Double(max(1, model.estimate?.items ?? 1))
        let share = model.progress.map { min(0.99, Double($0.items) / total) } ?? (model.report == nil ? 0 : 1)
        ZStack {
            Circle().stroke(Hue.teal.color.opacity(0.18), lineWidth: 25)
            Circle().trim(from: 0, to: share).stroke(LinearGradient(colors: [Color(0x3DF0C0, 0x3DF0C0), Color(0x00A6D6, 0x00A6D6)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                                     style: StrokeStyle(lineWidth: 25, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.easeOut(duration: 0.2), value: share)
            VStack(spacing: 0) { Text("\(Int(share * 100))%").title(42).monospacedDigit(); Text("do mapa").detail() }
        }
        .padding(13).frame(width: 210, height: 210)
    }
}
