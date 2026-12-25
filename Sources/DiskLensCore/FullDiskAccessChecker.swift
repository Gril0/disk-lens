import Foundation

public enum AccessStatus: Equatable, Sendable {
    case granted, denied
    /// nenhum dos arquivos de teste existe: não dá para afirmar
    case unknown
}

/// O macOS não tem uma pergunta direta para o Acesso Total ao Disco. O jeito é tentar abrir um arquivo que só ele libera.
/// O arquivo é aberto e fechado na hora; nada é lido.
public struct FullDiskAccessChecker: Sendable {
    public let probes: [URL]

    public init(probes: [URL] = FullDiskAccessChecker.systemProbes) { self.probes = probes }

    public static var systemProbes: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["Library/Application Support/com.apple.TCC/TCC.db", "Library/Safari/Bookmarks.plist", "Library/Safari/CloudTabs.db"]
            .map { home.appendingPathComponent($0) }
    }

    public func check() -> AccessStatus {
        var blocked = false
        for probe in probes {
            let descriptor = open(probe.path, O_RDONLY | O_CLOEXEC)
            if descriptor >= 0 { close(descriptor); return .granted }
            if errno == EPERM || errno == EACCES { blocked = true }
        }
        return blocked ? .denied : .unknown
    }
}
