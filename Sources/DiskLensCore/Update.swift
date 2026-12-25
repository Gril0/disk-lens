import Foundation
import Security

/// "0.2.1-beta": número, e o que vem depois do traço é uma versão de teste.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let description: String, isBeta: Bool
    private let numbers: [Int], label: [String]

    public init?(_ text: String) {
        let text = text.hasPrefix("v") ? String(text.dropFirst()) : text, parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? -1 }
        guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }), parts.count == 1 || !parts[1].isEmpty else { return nil }
        self.numbers = numbers; label = parts.count == 1 ? [] : parts[1].split(separator: ".").map(String.init); isBeta = parts.count > 1; description = text
    }

    public static func == (one: AppVersion, other: AppVersion) -> Bool { one.numbers == other.numbers && one.label == other.label }
    public static func < (one: AppVersion, other: AppVersion) -> Bool {
        if one.numbers != other.numbers { return one.numbers.lexicographicallyPrecedes(other.numbers) }
        // a definitiva vem depois das betas dela
        if one.label.isEmpty || other.label.isEmpty { return !one.label.isEmpty && other.label.isEmpty }
        for (left, right) in zip(one.label, other.label) where left != right {
            if let left = Int(left), let right = Int(right) { return left < right }
            return left < right
        }
        return one.label.count < other.label.count
    }
}

/// Uma versão publicada que esta pessoa pode instalar.
public struct AppRelease: Sendable, Equatable {
    public let version: AppVersion, notes: String, page: URL, file: URL, size: Int

    private struct Raw: Decodable {
        struct Asset: Decodable { let name: String, size: Int, browser_download_url: URL }
        let tag_name: String, draft: Bool, body: String?, html_url: URL, assets: [Asset]
    }

    public static let feed = URL(string: "https://api.github.com/repos/Gril0/disk-lens/releases?per_page=20")!
    private static let origin = "https://github.com/Gril0/disk-lens/releases/"

    /// A mais nova acima da atual, ou nil. Quem usa uma versão definitiva não recebe betas.
    public static func newest(in data: Data, above current: AppVersion) throws -> AppRelease? {
        try JSONDecoder().decode([Raw].self, from: data).compactMap { raw -> AppRelease? in
            guard !raw.draft, let version = AppVersion(raw.tag_name), version > current, current.isBeta || !version.isBeta, raw.html_url.absoluteString.hasPrefix(origin),
                  let file = raw.assets.first(where: { $0.name.hasSuffix(".dmg") && $0.browser_download_url.absoluteString.hasPrefix(origin + "download/") && (1...200_000_000).contains($0.size) }) else { return nil }
            return AppRelease(version: version, notes: raw.body ?? "", page: raw.html_url, file: file.browser_download_url, size: file.size)
        }
        .max { $0.version < $1.version }
    }
}

/// Troca o app instalado por outro mais novo. Só aceita um assinado com a mesma chave do que já está aqui.
public enum AppUpdate {
    public struct Problem: Error, Equatable { public let text: String; public init(_ text: String) { self.text = text } }

    /// Motivo para não dar para atualizar daqui, ou nil.
    public static func obstacle(_ app: URL) -> Problem? {
        // o macOS roda de um lugar temporário quando o app não foi arrastado para Aplicativos
        if app.path.contains("/AppTranslocation/") || app.path.hasPrefix("/Volumes/") { return Problem("Mova o Disk Lens para Aplicativos antes de atualizar.") }
        if (try? requirement(app)) == nil { return Problem("Esta cópia foi compilada aqui, então a atualização é pelo código.") }
        return FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) ? nil : Problem("Sem permissão para trocar o app nesta pasta.")
    }

    /// Demora: chame fora da linha principal. Devolve quando o app novo já está no lugar do antigo, que vai para a Lixeira.
    public static func install(_ image: URL, over app: URL, version: AppVersion, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        let manager = FileManager.default, rule = try requirement(app)
        guard let current = installedVersion(app), version > current else { throw Problem("Esta versão não é mais nova que a instalada.") }
        let mount = manager.temporaryDirectory.appendingPathComponent("disk-lens-\(UUID().uuidString)")
        try manager.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: mount) }
        guard run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautoopen", "-readonly", "-mountpoint", mount.path, image.path]) else { throw Problem("O arquivo baixado não abriu.") }
        defer { _ = run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path]) }
        // a cópia fica ao lado do app: mesma pasta, mesmo disco, para a troca ser de uma vez só
        let stage = app.deletingLastPathComponent().appendingPathComponent(".disk-lens-\(UUID().uuidString)"), fresh = stage.appendingPathComponent(app.lastPathComponent)
        do { try manager.createDirectory(at: stage, withIntermediateDirectories: true) } catch { throw Problem("Sem permissão para trocar o app nesta pasta.") }
        defer { try? manager.removeItem(at: stage) }
        guard run("/usr/bin/ditto", ["--noqtn", mount.appendingPathComponent("Disk Lens.app").path, fresh.path]) else { throw Problem("Não consegui copiar a versão nova.") }
        // confere a cópia, não o original: é ela que vai rodar
        try check(fresh, rule)
        guard installedVersion(fresh) == version else { throw Problem("O arquivo baixado é de outra versão.") }
        guard renamex_np(fresh.path, app.path, UInt32(RENAME_SWAP)) == 0 else { throw Problem(errno == EPERM || errno == EACCES ? "O macOS não deixou trocar o app." : "Não consegui trocar o app.") }
        // agora o antigo está na pasta de preparo
        try? trash(fresh)
    }

    /// Abre o app de novo assim que este processo terminar.
    public static func reopen(_ app: URL, after process: Int32) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "n=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $n -lt 100 ]; do /bin/sleep 0.2; n=$((n+1)); done; exec /usr/bin/open \"$2\"", "sh", String(process), app.path]
        try? task.run()
    }

    private static func installedVersion(_ app: URL) -> AppVersion? {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        return (info?["DiskLensVersion"] as? String).flatMap(AppVersion.init)
    }

    /// Quem pode substituir este app: o mesmo identificador, assinado com o mesmo certificado.
    static func requirement(_ app: URL) throws -> SecRequirement {
        var code: SecStaticCode?, info: CFDictionary?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess, let info = info as? [CFString: Any],
              // sem certificado, a assinatura só diz que o arquivo não mudou, não de quem ele é
              let chain = info[kSecCodeInfoCertificates] as? [SecCertificate], !chain.isEmpty,
              SecCodeCopyDesignatedRequirement(code, [], &rule) == errSecSuccess, let rule else { throw Problem("Este app não tem uma assinatura que dê para conferir.") }
        try check(app, rule)
        return rule
    }

    static func check(_ app: URL, _ rule: SecRequirement) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code, SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess else {
            throw Problem("A versão baixada não foi assinada por quem fez este app. Nada foi trocado.")
        }
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool); task.arguments = arguments
        task.standardOutput = FileHandle.nullDevice; task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return false }
        task.waitUntilExit()
        return task.terminationStatus == 0
    }
}
