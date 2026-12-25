import AppKit
import ServiceManagement

/// Abrir junto com o Mac. Só vale para a cópia instalada: a da pasta do projeto é refeita a cada compilação.
@MainActor
enum LoginItem {
    static var isInstalledCopy: Bool {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().path
        return Bundle.main.bundleURL.pathExtension == "app" && ["/Applications", NSHomeDirectory() + "/Applications"].contains(folder)
    }

    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        guard isInstalledCopy else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSLog("início automático: %@", error.localizedDescription) }
        // o macOS pode pedir a confirmação da pessoa nos Ajustes
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    /// O macOS avisa, no evento de abertura, quando foi ele que abriu o app ao iniciar a sessão. Só vale ler durante a abertura.
    static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
