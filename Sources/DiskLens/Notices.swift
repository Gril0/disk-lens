import AppKit
import DiskLensCore
import UniformTypeIdentifiers
import UserNotifications

/// O que a regra acabou de mover, pronto para virar um aviso.
struct RuleNotice: Equatable, Sendable {
    let title: String, body: String, paths: [String]

    /// nil quando nada foi movido
    init?(_ record: ChangeRecord, place: String, home: String) {
        let done = record.items.filter { $0.status == .done }.compactMap(\.result)
        guard !done.isEmpty else { return nil }
        paths = done
        title = done.count == 1 ? "\((done[0] as NSString).lastPathComponent) foi movido" : "\(ByteText.count(done.count)) arquivos foram movidos"
        var folders: [String] = []
        for path in done { let text = Destination(path: (path as NSString).deletingLastPathComponent, home: home)?.text ?? "outra pasta"; if !folders.contains(text) { folders.append(text) } }
        body = "De \(place) para \(folders.prefix(3).formatted(.list(type: .and).locale(Locale(identifier: "pt_BR"))))\(folders.count > 3 ? " e outras pastas" : "")."
    }
}

/// Avisos do macOS quando a regra move algo, com Abrir e Mostrar no Finder.
@MainActor
final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    /// o arquivo saiu de onde o app deixou: mostra o Histórico
    var openHistory: () -> Void = {}
    /// fora do app instalado, como nos testes, o macOS não aceita avisos
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    func start() {
        guard let center else { return }
        center.delegate = self
        let open = UNNotificationAction(identifier: "abrir", title: "Abrir", options: .foreground), show = UNNotificationAction(identifier: "mostrar", title: "Mostrar no Finder", options: .foreground)
        center.setNotificationCategories([UNNotificationCategory(identifier: "um", actions: [open, show], intentIdentifiers: []), UNNotificationCategory(identifier: "varios", actions: [show], intentIdentifiers: [])])
    }

    /// O macOS pergunta uma vez só. Quem recusar continua com a regra e vê tudo no Histórico.
    func askPermission() { center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }

    func post(_ notice: RuleNotice) {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.categoryIdentifier = notice.paths.count == 1 ? "um" : "varios"
        content.userInfo = ["paths": Array(notice.paths.prefix(20))]
        center?.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let paths = response.notification.request.content.userInfo["paths"] as? [String] ?? [], action = response.actionIdentifier
        guard action != UNNotificationDismissActionIdentifier else { return }
        await handle(action, paths)
    }

    private func handle(_ action: String, _ paths: [String]) {
        let left = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !left.isEmpty else { return openHistory() }
        if action == "abrir" { NSWorkspace.shared.open(URL(fileURLWithPath: left[0])) } else { AppModel.reveal(left) }
    }
}

/// Programas que podem estar editando um arquivo.
enum Editors {
    /// Um programa aberto agora edita este tipo. Quem só mostra, como navegadores e o próprio Claude, não conta.
    static func isRunning(for path: String) -> Bool {
        guard let type = UTType(filenameExtension: (path as NSString).pathExtension) else { return false }
        let reader: RoleReading = LaunchServicesRoles(), editors = Set(reader.editors(of: type).map { $0.lowercased() })
        return NSWorkspace.shared.runningApplications.contains { $0.activationPolicy == .regular && $0.bundleIdentifier.map { editors.contains($0.lowercased()) } == true }
    }
}

/// O jeito novo de perguntar quem abre um tipo não diz se é para editar ou só ver. Esta chamada antiga ainda é a única que diz.
private protocol RoleReading { func editors(of type: UTType) -> [String] }
private struct LaunchServicesRoles: RoleReading {
    @available(macOS, deprecated: 14)
    func editors(of type: UTType) -> [String] { LSCopyAllRoleHandlersForContentType(type.identifier as CFString, .editor)?.takeRetainedValue() as? [String] ?? [] }
}
