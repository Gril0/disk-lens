import Foundation

/// O que o app sabe sobre pastas conhecidas: quem criou e se dá para mover.
enum FolderKnowledge {
    /// nome em minúsculas → app que criou, símbolo
    private static let creators: [(String, String, String)] = [
        ("github", "GitHub Desktop", "chevron.left.forwardslash.chevron.right"), ("paradox interactive", "um jogo da Paradox", "gamecontroller.fill"),
        ("blackmagic", "DaVinci Resolve", "film.fill"), ("davinci", "DaVinci Resolve", "film.fill"), ("resolve project", "DaVinci Resolve", "film.fill"),
        ("cacheclip", "DaVinci Resolve", "film.fill"), ("photo booth", "Photo Booth", "camera.fill"), ("garageband", "GarageBand", "guitars.fill"),
        ("goodnotes", "Goodnotes", "pencil.and.scribble"), ("zoom", "Zoom", "video.fill"), ("adobe", "Adobe", "paintbrush.fill"), ("parallels", "Parallels", "macwindow"),
        ("virtual machines", "VMware", "macwindow"), ("steam", "Steam", "gamecontroller.fill"), ("unity", "Unity", "cube.fill"), ("arduino", "Arduino", "cpu"),
        ("obsidian", "Obsidian", "note.text"), ("logic pro", "Logic Pro", "music.note"), ("audacity", "Audacity", "waveform"), ("camtasia", "Camtasia", "video.fill"),
    ]
    private static let bundles = ["app": "um app", "photoslibrary": "Fotos", "imovielibrary": "iMovie", "fcpbundle": "Final Cut Pro", "tvlibrary": "TV",
                                  "musiclibrary": "Música", "photoboothlibrary": "Photo Booth", "band": "GarageBand", "logicx": "Logic Pro", "theater": "iMovie"]

    struct Facts { let origin: String, movable: Bool, note: String, symbol: String }

    /// Pastas que parecem arquivo no Finder: não se entra nelas.
    static func isBundle(_ name: String) -> Bool { bundles[(name as NSString).pathExtension.lowercased()] != nil }

    /// Nome de uma palavra só precisa bater inteiro: "unity" não pode pegar "community".
    private static func matches(_ name: String, _ key: String) -> Bool { key.contains(" ") ? name.contains(key) : name == key || name.hasPrefix(key + " ") }

    static func facts(name: String, isProject: Bool, symbol: String) -> Facts {
        if let app = bundles[(name as NSString).pathExtension.lowercased()] {
            return Facts(origin: "Criada por \(app)", movable: false, note: "Só abra e organize por dentro do próprio app.", symbol: "shippingbox.fill")
        }
        let lower = name.lowercased()
        if let match = creators.first(where: { matches(lower, $0.0) }) {
            return Facts(origin: "Criada por \(match.1)", movable: false, note: "O app procura os arquivos aqui. Recebe tag, mas não sai do lugar.", symbol: match.2)
        }
        if ["tv", "music", "media.localized", "itunes"].contains(lower) {
            return Facts(origin: "Criada pelo macOS", movable: false, note: "É a biblioteca de um app do macOS. Não mova.", symbol: "shippingbox.fill")
        }
        if isProject {
            return Facts(origin: "Projeto de código", movable: false, note: "Conta como um item só: os arquivos de dentro não recebem tag.", symbol: "chevron.left.forwardslash.chevron.right")
        }
        return Facts(origin: "Sua pasta", movable: true, note: "Pasta sua. Pode ser organizada.", symbol: symbol)
    }

    /// Nome legível para as pastas que os apps criam em Biblioteca: "UBF8T346G9.com.exemplo.App" vira "App".
    static func appName(_ raw: String, resolve: (String) -> String?) -> String {
        var name = raw.hasSuffix(".app") ? String(raw.dropLast(4)) : raw
        if let dot = name.firstIndex(of: "."), name.distance(from: name.startIndex, to: dot) == 10, name[..<dot].allSatisfy({ $0.isUppercase || $0.isNumber }) {
            name = String(name[name.index(after: dot)...])
        }
        if name.hasPrefix("group.") { name = String(name.dropFirst(6)) }
        guard name.split(separator: ".").count >= 3, !name.contains(" ") else { return name }
        if let known = resolve(name) { return known }
        if name.hasPrefix("com.apple.") { return "Apps e serviços da Apple" }
        let last = String(name.split(separator: ".").last!)
        return last.prefix(1).uppercased() + last.dropFirst()
    }

    /// "com~apple~CloudDocs" vira "iCloud Drive"; "GoogleDrive-conta" vira "Google Drive", sem mostrar a conta.
    static func cloudName(_ raw: String) -> String {
        if raw == "com~apple~CloudDocs" { return "iCloud Drive" }
        if raw.contains("~") {
            let last = String(raw.split(separator: "~").last ?? "")
            return last.prefix(1).uppercased() + last.dropFirst()
        }
        let service = String(raw.split(separator: "-").first ?? Substring(raw))
        return ["GoogleDrive": "Google Drive", "OneDrive": "OneDrive", "Dropbox": "Dropbox", "Box": "Box"][service] ?? service
    }
}
