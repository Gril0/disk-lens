import Foundation

/// O mapa do disco: uma entrada por pasta, já somada com o que há dentro.
public struct ScanResult: Sendable {
    public struct Node: Sendable {
        public let name: String, parent: Int32
        public var bytes: Int64 = 0, files: Int32 = 0, folders: Int32 = 0
        /// data do arquivo mais novo, em segundos desde 1970
        public var newest: Int64 = 0
    }

    public struct File: Sendable, Equatable {
        public let name: String, folder: Int32, bytes: Int64, modified: Int64, isCloudOnly: Bool
    }

    public struct Problem: Sendable {
        public enum Reason: Sendable { case denied, cloudOnly, skipped, other }
        public let folder: Int32, reason: Reason
    }

    public let root: String
    public private(set) var nodes: [Node]
    /// arquivos guardados um a um: os soltos nos lugares principais e os muito grandes
    public let files: [File]
    public let problems: [Problem]
    public let seconds: Double, isCancelled: Bool
    private var starts: [Int32] = [], list: [Int32] = []

    init(root: String, nodes: [Node], files: [File], problems: [Problem], seconds: Double, isCancelled: Bool) {
        self.root = root; self.nodes = nodes; self.files = files; self.problems = problems; self.seconds = seconds; self.isCancelled = isCancelled
        // toda pasta entra depois da mãe: de trás para frente, uma passada soma a árvore inteira
        for index in self.nodes.indices.reversed() where self.nodes[index].parent >= 0 {
            let node = self.nodes[index], parent = Int(node.parent)
            self.nodes[parent].bytes += node.bytes
            self.nodes[parent].files += node.files
            self.nodes[parent].folders += node.folders + 1
            self.nodes[parent].newest = max(self.nodes[parent].newest, node.newest)
        }
        var counts = [Int32](repeating: 0, count: nodes.count + 1)
        for node in nodes where node.parent >= 0 { counts[Int(node.parent) + 1] += 1 }
        for index in 1..<max(1, counts.count) { counts[index] += counts[index - 1] }
        starts = counts
        list = [Int32](repeating: 0, count: max(0, nodes.count - 1))
        for (index, node) in nodes.enumerated() where node.parent >= 0 {
            list[Int(counts[Int(node.parent)])] = Int32(index)
            counts[Int(node.parent)] += 1
        }
    }

    public func children(_ index: Int) -> ArraySlice<Int32> { list[Int(starts[index])..<Int(starts[index + 1])] }

    public func child(_ index: Int, _ name: String) -> Int? { children(index).first { nodes[Int($0)].name == name }.map(Int.init) }

    /// caminho a partir da raiz do scan, como "Users/ana/Documents"
    public func find(_ path: String) -> Int? {
        guard !nodes.isEmpty else { return nil }
        var index = 0
        for part in path.split(separator: "/") {
            guard let next = child(index, String(part)) else { return nil }
            index = next
        }
        return index
    }

    public func path(_ index: Int) -> String {
        var parts: [String] = [], current = index
        while nodes[current].parent >= 0 { parts.append(nodes[current].name); current = Int(nodes[current].parent) }
        return "/" + parts.reversed().joined(separator: "/")
    }
}
