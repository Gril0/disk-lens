import CoreServices
import DiskLensCore
import Foundation

/// Busca pelo nome: as pastas vêm do mapa; os arquivos dentro delas, do Spotlight, que já tem o índice pronto. Só lê.
enum FileSearch {
    static func find(_ text: String, _ report: DiskReport) -> [DiskItem] {
        let folders = report.places.compactMap(\.node).map(report.scan.path) + ["Mobile Documents", "CloudStorage"].map { "\(report.home)/Library/\($0)" }
        return DiskItem.ranked(report.search(text) + spotlight(text, folders), text)
    }

    /// O que a pessoa digita é texto, nunca comando: aspas, barra e asterisco perdem o sentido especial.
    static func expression(_ text: String) -> String {
        let safe = text.reduce(into: "") { result, letter in
            if "\\\"'*?".contains(letter) { result.append("\\") }
            result.append(letter)
        }
        return "kMDItemFSName == \"*\(safe)*\"cd"
    }

    private static func spotlight(_ text: String, _ folders: [String]) -> [DiskItem] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let query = MDQueryCreate(nil, expression(text) as CFString, nil, nil) else { return [] }
        MDQuerySetSearchScope(query, folders as CFArray, 0)
        MDQuerySetMaxCount(query, 1000)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            guard let raw = MDQueryGetResultAtIndex(query, index), let path = MDItemCopyAttribute(unsafeBitCast(raw, to: MDItem.self), kMDItemPath) as? String,
                  !path.contains("/."), !path.contains("/node_modules/") else { return nil }
            var info = stat()
            // pasta já veio do mapa, com o tamanho somado
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            return DiskItem(path: path, isFolder: false, bytes: Int64(info.st_blocks) * 512, modified: Int64(info.st_mtimespec.tv_sec))
        }
    }
}
