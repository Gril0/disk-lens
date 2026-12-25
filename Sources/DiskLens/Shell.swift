import DiskLensCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isOnboarded { Shell() } else { WelcomeView() }
        }
        .foregroundStyle(Theme.text).background(Theme.background).ignoresSafeArea()
        .sheet(item: Binding { model.preview } set: { model.preview = $0 }) { ApprovalView(preview: $0) }
        .sheet(item: Binding { model.ruleDraft } set: { model.ruleDraft = $0 }) { RuleView(place: $0.place, kinds: $0.kinds) }
        .sheet(isPresented: Binding { model.chat.showsPlanNotice } set: { model.chat.showsPlanNotice = $0 }) { PlanNoticeView() }
        .sheet(isPresented: Binding { model.updates.isShowing } set: { model.updates.isShowing = $0 }) { UpdateView() }
        .overlay { if let work = model.working { WorkingView(work: work) } }
        .alert("Disk Lens", isPresented: Binding { model.alert != nil } set: { if !$0 { model.alert = nil } }) { Button("Entendi") {} } message: { Text(model.alert ?? "") }
    }
}

enum AppInfo {
    /// "0.1.0-beta", do arquivo VERSION, colocado no app pelo build.sh
    static let version = Bundle.main.object(forInfoDictionaryKey: "DiskLensVersion") as? String ?? ProcessInfo.processInfo.environment["DISK_LENS_VERSAO"] ?? "de desenvolvimento"
}

struct Shell: View {
    /// sugestão que já aparece aberta em Revisar
    var opened: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Group {
                switch model.screen {
                case .overview, .explore, .tags, .review, .doubts:
                    if let report = model.report { reportScreen(report) } else { WaitingView() }
                case .analysis: AnalysisView()
                case .history: HistoryView()
                case .chat: ChatView()
                case .connections: ConnectionsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // ao trocar de tela, olha o que mudou no Finder; em Tags e Revisar, continua olhando
        .task(id: model.screen) {
            repeat {
                if NSApp.isActive { await model.refreshFromFinder() }
                try? await Task.sleep(for: .seconds(5))
            } while !Task.isCancelled && [.tags, .review].contains(model.screen)
        }
    }

    @ViewBuilder private func reportScreen(_ report: DiskReport) -> some View {
        switch model.screen {
        case .explore: ExploreView(report: report)
        case .tags: TagsView()
        case .review: ReviewView(opened: opened)
        case .doubts: DoubtsView()
        default: OverviewView(report: report)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Screen.allCases) { screen in
                let on = model.screen == screen
                Button { model.open(screen) } label: {
                    HStack(spacing: 11) {
                        Tile(symbol: screen.symbol, hue: screen.hue, size: 28)
                        Text(screen.rawValue).font(.system(size: 14, weight: on ? .semibold : .medium))
                        Spacer(minLength: 4)
                        if badge(screen) > 0 { Badge(text: "\(badge(screen))", background: Color(0xD8342B, 0xD8342B), color: .white) }
                    }
                    .padding(.horizontal, 10).frame(minHeight: 42)
                    .background(on ? Theme.selected : .clear, in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer()
            if model.access == .denied {
                Button { AppModel.openPrivacySettings() } label: {
                    Label("Liberar acesso ao disco", systemImage: "lock.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orangeText)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Theme.orangeSoft, in: .rect(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain).padding(.bottom, 10)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("Macintosh HD").font(.system(size: 13, weight: .semibold))
                Meter(value: model.usedShare, color: Hue.azure.color)
                if let estimate = model.estimate { Text("\(ByteText.size(estimate.freeBytes)) livres de \(ByteText.size(estimate.totalBytes))").detail(12) }
                if let release = model.updates.release {
                    Button("Atualizar para \(release.version.description)") { model.updates.isShowing = true }.buttonStyle(Pill(kind: .soft(Theme.blueSoft, Theme.link), height: 32, wide: true)).padding(.top, 4)
                } else {
                    Button("Versão \(AppInfo.version)") { model.updates.isShowing = true }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.secondary).help("Procurar atualizações")
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.horizontal, 14).padding(.top, 54).padding(.bottom, 20).frame(width: 224).background(Theme.sidebar)
    }

    private func badge(_ screen: Screen) -> Int {
        switch screen {
        case .review: model.shownSuggestions
        case .doubts: model.openDoubts
        default: 0
        }
    }
}
