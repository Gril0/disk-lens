import Foundation
import Testing
@testable import DiskLensCore

func withTree(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("disk-lens-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

func write(_ folder: URL, _ path: String, _ size: Int = 10_000) throws {
    let file = folder.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 7, count: size).write(to: file)
}

@Suite struct Scan {
    @Test func somaIgualAoSistema() throws {
        try withTree { folder in
            for index in 0..<300 { try write(folder, "a\(index % 7)/b\(index % 3)/arquivo \(index).bin", 1000 + index * 37) }
            let result = DiskScanner(root: folder.path).run()
            var expected: Int64 = 0
            for case let url as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])! {
                let values = try url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
                if values.isRegularFile == true { expected += Int64(values.totalFileAllocatedSize ?? 0) }
            }
            #expect(result.nodes[0].bytes == expected)
            #expect(result.nodes[0].files == 300)
            #expect(result.nodes[0].folders == 28)
            #expect(result.path(result.find("a1/b1")!) == "/a1/b1")
        }
    }

    @Test func hardLinkContaUmaVez() throws {
        try withTree { folder in
            try write(folder, "a/original", 500_000)
            let once = DiskScanner(root: folder.path).run().nodes[0].bytes
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("b"), withIntermediateDirectories: true)
            try FileManager.default.linkItem(at: folder.appendingPathComponent("a/original"), to: folder.appendingPathComponent("b/outro"))
            let result = DiskScanner(root: folder.path).run()
            #expect(result.nodes[0].bytes == once)
            #expect(result.nodes[0].files == 2)
        }
    }

    @Test func naoSegueLinkSimbolico() throws {
        try withTree { outside in
            try write(outside, "grande", 900_000)
            try withTree { folder in
                try write(folder, "meu", 1000)
                try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("atalho"), withDestinationURL: outside)
                #expect(DiskScanner(root: folder.path).run().nodes[0].files == 1)
            }
        }
    }

    @Test func pastaBloqueadaViraProblemaESegue() throws {
        try withTree { folder in
            try write(folder, "livre/a"); try write(folder, "fechada/b")
            let closed = folder.appendingPathComponent("fechada").path
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed) }
            let result = DiskScanner(root: folder.path).run()
            #expect(result.nodes[0].files == 1)
            #expect(result.problems.map { result.path(Int($0.folder)) } == ["/fechada"])
        }
    }

    @Test func pulaOQueFoiPedido() throws {
        try withTree { folder in
            try write(folder, "a/x"); try write(folder, "b/y")
            let result = DiskScanner(root: folder.path, skipped: ["/b"]).run()
            #expect(result.nodes[0].files == 1)
            #expect(result.problems.first?.reason == .skipped)
        }
    }

    @Test func cancelarPara() throws {
        try withTree { folder in
            try write(folder, "a/x")
            let scanner = DiskScanner(root: folder.path)
            scanner.cancel()
            #expect(scanner.run().isCancelled)
        }
    }

    @Test func estimativaDoVolume() throws {
        let estimate = try #require(VolumeEstimate.read(NSTemporaryDirectory()))
        #expect(estimate.items > 0)
        #expect(estimate.usedBytes > 0 && estimate.usedBytes < estimate.totalBytes)
    }
}
