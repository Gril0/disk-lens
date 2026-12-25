import Foundation

/// Nível 1: percorre os metadados com várias pastas em paralelo. Só lê; não abre arquivos nem baixa nada da nuvem.
public final class DiskScanner: @unchecked Sendable {
    public struct Progress: Sendable { public var items = 0, bytes: Int64 = 0, folder = ""; public init() {} }

    private struct Work { let index: Int32, path: String }
    private struct Link: Hashable { let device: Int32, file: UInt64 }

    private let root: String, skipped: Set<String>, looseFolders: Set<String>, bigFile: Int64, workers: Int
    private let state = NSCondition()
    private var queue: [Work] = [], busy = 0, cancelled = false
    private var nodes: [ScanResult.Node] = [], files: [ScanResult.File] = [], problems: [ScanResult.Problem] = []
    private var links: Set<Link> = [], current = Progress()

    /// Seis linhas de trabalho: medido em um M5, mais do que isso não acelera e só ocupa o Mac.
    /// `skipped` e `looseFolders` são caminhos completos a partir da raiz do scan, como "/Users/ana/Downloads".
    public init(root: String, skipped: Set<String> = [], looseFolders: Set<String> = [], bigFile: Int64 = DiskReport.bigFile,
                workers: Int = min(6, ProcessInfo.processInfo.activeProcessorCount)) {
        self.root = root; self.skipped = skipped; self.looseFolders = looseFolders; self.bigFile = bigFile; self.workers = workers
    }

    public var progress: Progress { state.withLock { current } }
    public func cancel() { state.withLock { cancelled = true; state.broadcast() } }

    /// Demora: chame fora da linha principal.
    public func run() -> ScanResult {
        // segunda trava, além de pular o que está só na nuvem: o macOS recusa em vez de baixar
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        let start = Date()
        nodes = [ScanResult.Node(name: "", parent: -1)]
        queue = [Work(index: 0, path: "")]
        let group = DispatchGroup()
        for _ in 0..<workers {
            group.enter()
            let thread = Thread { self.work(); group.leave() }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        group.wait()
        return ScanResult(root: root, nodes: nodes, files: files, problems: problems, seconds: Date().timeIntervalSince(start), isCancelled: cancelled)
    }

    private func work() {
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 256 * 1024, alignment: 16)
        defer { buffer.deallocate() }
        while true {
            state.lock()
            while queue.isEmpty, busy > 0, !cancelled { state.wait() }
            guard !cancelled, let next = queue.popLast() else { state.broadcast(); state.unlock(); return }
            busy += 1
            state.unlock()
            read(next, buffer)
        }
    }

    private func finish(_ update: () -> Void) {
        state.lock()
        update()
        busy -= 1
        state.broadcast()
        state.unlock()
    }

    private func read(_ folder: Work, _ buffer: UnsafeMutableRawPointer) {
        let descriptor = open(root + folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            finish { problems.append(.init(folder: folder.index, reason: code == EACCES || code == EPERM ? .denied : code == EDEADLK ? .cloudOnly : .other)) }
            return
        }
        defer { close(descriptor) }

        var request = attrlist()
        request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        request.commonattr = Want.returned | Want.name | Want.device | Want.type | Want.modified | Want.flags | Want.fileID | Want.error
        request.dirattr = Want.mount
        request.fileattr = Want.linkCount | Want.allocated

        let keepsAll = looseFolders.contains(folder.path)
        var bytes: Int64 = 0, count: Int32 = 0, newest: Int64 = 0, items = 0, failed = false
        var folders: [(name: String, problem: ScanResult.Problem.Reason?)] = [], kept: [ScanResult.File] = [], shared: [(Link, Int64)] = []

        while true {
            let found = getattrlistbulk(descriptor, &request, buffer, 256 * 1024, 0)
            if found <= 0 { failed = found < 0; break }
            var entry = UnsafeRawPointer(buffer)
            for _ in 0..<found {
                let size = Int(entry.loadUnaligned(as: UInt32.self))
                defer { entry += size }
                items += 1
                let common = entry.loadUnaligned(fromByteOffset: 4, as: UInt32.self)
                let directory = entry.loadUnaligned(fromByteOffset: 12, as: UInt32.self), file = entry.loadUnaligned(fromByteOffset: 16, as: UInt32.self)
                var at = 24
                func take<T>(_ type: T.Type) -> T { defer { at += MemoryLayout<T>.size }; return entry.loadUnaligned(fromByteOffset: at, as: type) }
                if common & Want.error != 0, take(UInt32.self) != 0 { continue }
                guard common & Want.name != 0 else { continue }
                let nameStart = at + Int(entry.loadUnaligned(fromByteOffset: at, as: Int32.self))
                at += 8
                let name = { String(cString: entry.advanced(by: nameStart).assumingMemoryBound(to: CChar.self)) }
                let device = common & Want.device != 0 ? take(Int32.self) : 0
                let type = common & Want.type != 0 ? take(UInt32.self) : 0
                var modified: Int64 = 0
                if common & Want.modified != 0 { modified = take(Int64.self); at += 8 }
                let flags = common & Want.flags != 0 ? take(UInt32.self) : 0
                let fileID = common & Want.fileID != 0 ? take(UInt64.self) : 0
                let isCloudOnly = flags & UInt32(SF_DATALESS) != 0

                if type == Want.folderType {
                    let mount = directory & Want.mount != 0 ? take(UInt32.self) : 0
                    if mount & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0 { continue } // outro volume
                    let text = name()
                    folders.append((text, isCloudOnly ? .cloudOnly : skipped.contains(folder.path + "/" + text) ? .skipped : nil))
                } else if type == Want.fileType {
                    let linkCount = file & Want.linkCount != 0 ? take(UInt32.self) : 1
                    let allocated = file & Want.allocated != 0 ? take(Int64.self) : 0
                    count += 1
                    newest = max(newest, modified)
                    if linkCount > 1 { shared.append((Link(device: device, file: fileID), allocated)) } else { bytes += allocated }
                    if keepsAll || allocated >= bigFile {
                        kept.append(.init(name: name(), folder: folder.index, bytes: allocated, modified: modified, isCloudOnly: isCloudOnly))
                    }
                }
            }
        }

        finish {
            // arquivo com hard link ocupa espaço uma vez só
            for (link, size) in shared where links.insert(link).inserted { bytes += size }
            nodes[Int(folder.index)].bytes = bytes
            nodes[Int(folder.index)].files = count
            nodes[Int(folder.index)].newest = newest
            if failed { problems.append(.init(folder: folder.index, reason: .other)) }
            files.append(contentsOf: kept)
            for (name, problem) in folders {
                let index = Int32(nodes.count)
                nodes.append(.init(name: name, parent: folder.index))
                if let problem { problems.append(.init(folder: index, reason: problem)) } else { queue.append(Work(index: index, path: folder.path + "/" + name)) }
            }
            current.items += items
            current.bytes += bytes
            current.folder = folder.path
        }
    }
}

/// Constantes de sys/attr.h, com o tipo que o attrlist espera.
private enum Want {
    static let name: UInt32 = 0x1, device: UInt32 = 0x2, type: UInt32 = 0x8, modified: UInt32 = 0x400, flags: UInt32 = 0x40000
    static let fileID: UInt32 = 0x0200_0000, error: UInt32 = 0x2000_0000, returned: UInt32 = 0x8000_0000
    static let mount: UInt32 = 0x4, linkCount: UInt32 = 0x1, allocated: UInt32 = 0x4
    static let fileType: UInt32 = 1, folderType: UInt32 = 2 // VREG e VDIR
}
