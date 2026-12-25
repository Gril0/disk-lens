import Foundation

/// Nível 0: o tamanho do trabalho, na hora, sem percorrer pastas.
public struct VolumeEstimate: Sendable, Equatable {
    public let totalBytes: Int64, freeBytes: Int64
    /// arquivos e pastas somados, do volume de dados
    public let items: Int
    public var usedBytes: Int64 { max(0, totalBytes - freeBytes) }

    public init(totalBytes: Int64, freeBytes: Int64, items: Int) { self.totalBytes = totalBytes; self.freeBytes = freeBytes; self.items = items }

    public static func read(_ path: String) -> VolumeEstimate? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let block = Int64(info.f_bsize)
        return VolumeEstimate(totalBytes: Int64(info.f_blocks) * block, freeBytes: Int64(info.f_bavail) * block, items: Int(info.f_files) - Int(info.f_ffree))
    }

    public var effort: String { items < 300_000 ? "Leve" : items < 2_000_000 ? "Médio" : "Grande" }
}
