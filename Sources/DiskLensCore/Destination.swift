import Foundation

/// Uma pasta de destino escolhida pela pessoa ou proposta pela IA: sempre um lugar principal e uma pasta dentro dele.
public struct Destination: Sendable, Equatable {
    public let place: String, folder: String

    /// nil quando o lugar não existe ou o nome não serve
    public init?(place: String, folder: String) {
        guard AutoRule.folders[place] != nil, let name = Self.folderName(folder) else { return nil }
        self.place = place; self.folder = name
    }

    /// de "/Users/ana/Documents/Recibos" para Documentos › Recibos
    public init?(path: String, home: String) {
        let parts = path.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        guard path.hasPrefix(home + "/"), parts.count == 2, let place = AutoRule.folders.first(where: { $0.value == parts[0] })?.key else { return nil }
        self.place = place; folder = parts[1]
    }

    public func path(in home: String) -> String { "\(home)/\(AutoRule.folders[place]!)/\(folder)" }
    public var text: String { "\(place) › \(folder)" }

    /// Nome que serve para uma pasta e não é de um app, ou nil.
    public static func folderName(_ text: String) -> String? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 60, !name.hasPrefix("."), name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)) == nil,
              FolderKnowledge.facts(name: name, isProject: false, symbol: "").movable else { return nil }
        return name
    }
}
