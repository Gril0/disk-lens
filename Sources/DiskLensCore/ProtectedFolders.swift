import Foundation

/// Sem o Acesso Total ao Disco, abrir estas pastas faria o macOS mostrar um pedido atrás do outro. Nesse caso o scan nem tenta.
public enum ProtectedFolders {
    public static func toSkip(home: String, access: AccessStatus) -> Set<String> {
        guard access != .granted else { return [] }
        let library = ["Containers", "Group Containers", "Mail", "Messages", "Safari", "Calendars", "HomeKit", "Suggestions", "Cookies", "Metadata",
                       "Accounts", "IdentityServices", "Sharing", "Biome", "PersonalizationPortrait", "Shortcuts", "StatusKit", "Trial", "Weather",
                       "DuetExpertCenter", "IntelligencePlatform", "ContainerManager", "Daemon Containers", "Autosave Information", "Caches/com.apple.HomeKit",
                       "Caches/CloudKit", "Caches/com.apple.Safari", "Application Support/AddressBook", "Application Support/CallHistoryDB",
                       "Application Support/CloudDocs", "Application Support/com.apple.TCC", "Application Support/Knowledge", "Application Support/com.apple.sharedfilelist",
                       "Application Support/FileProvider", "Application Support/FaceTime", "Application Support/MobileSync", "Application Support/com.apple.avfoundation"]
        return Set(library.map { "\(home)/Library/\($0)" } + ["\(home)/Pictures/Photos Library.photoslibrary", "\(home)/Music/Music", "\(home)/.Trash"])
    }
}
