import Foundation
import Testing
@testable import DiskLensCore

@Suite struct Atualizacao {
    @Test func ordemDasVersoes() throws {
        let order = ["0.2.0-beta", "0.2.0-beta.2", "0.2.0-beta.10", "0.2.0", "0.2.1-beta", "0.2.1", "0.10.0", "1.0.0"].compactMap(AppVersion.init)
        #expect(order.count == 8 && order.shuffled().sorted() == order)
        #expect(AppVersion("v0.2.1") == AppVersion("0.2.1") && AppVersion("0.2.1-beta")?.isBeta == true)
        for text in ["", "1.2", "1.2.x", "1.2.3-", "dev", "1.2.3.4", "-1.0.0", "de desenvolvimento"] { #expect(AppVersion(text) == nil, "\(text)") }
    }

    private func feed(_ list: [(tag: String, draft: Bool, file: String)]) -> Data {
        try! JSONSerialization.data(withJSONObject: list.map { item in
            ["tag_name": item.tag, "draft": item.draft, "prerelease": true, "body": "Novidades", "html_url": "https://github.com/Gril0/disk-lens/releases/tag/\(item.tag)",
             "assets": [["name": "a.dmg.sha256", "size": 91, "browser_download_url": "https://github.com/Gril0/disk-lens/releases/download/x/a.sha256"], ["name": "a.dmg", "size": 9, "browser_download_url": item.file]]] as [String: Any]
        })
    }
    private let good = "https://github.com/Gril0/disk-lens/releases/download/x/a.dmg"

    @Test func escolheAMaisNovaQueServe() throws {
        let data = feed([("v0.2.0-beta", false, good), ("v0.3.0-beta", false, good), ("v0.2.5", false, good), ("v0.9.0", true, good), ("teste", false, good)])
        #expect(try AppRelease.newest(in: data, above: AppVersion("0.2.0-beta")!)?.version.description == "0.3.0-beta")
        #expect(try AppRelease.newest(in: data, above: AppVersion("0.2.0")!)?.version.description == "0.2.5") // quem está na definitiva não recebe beta
        #expect(try AppRelease.newest(in: data, above: AppVersion("0.3.0-beta")!) == nil)
    }

    @Test func soBaixaDoRepositorioCerto() throws {
        for file in ["https://github.com/outro/disk-lens/releases/download/x/a.dmg", "http://github.com/Gril0/disk-lens/releases/download/x/a.dmg", "https://github.com.exemplo.com/Gril0/disk-lens/releases/download/x/a.dmg", "file:///tmp/a.dmg"] {
            #expect(try AppRelease.newest(in: feed([("v9.0.0", false, file)]), above: AppVersion("0.2.0-beta")!) == nil, "\(file)")
        }
        #expect(throws: (any Error).self) { try AppRelease.newest(in: Data("{}".utf8), above: AppVersion("0.2.0")!) }
    }

    @Test func semCertificadoNaoAtualiza() throws {
        try withTree { folder in
            let app = folder.appendingPathComponent("Disk Lens.app")
            try write(folder, "Disk Lens.app/Contents/MacOS/DiskLens")
            #expect(throws: AppUpdate.Problem.self) { try AppUpdate.requirement(app) }
            #expect(AppUpdate.obstacle(app) != nil && AppUpdate.obstacle(URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/d/Disk Lens.app"))?.text.contains("Aplicativos") == true)
            #expect(throws: AppUpdate.Problem.self) { try AppUpdate.install(folder.appendingPathComponent("nada.dmg"), over: app, version: AppVersion("9.0.0")!) }
        }
    }
}
