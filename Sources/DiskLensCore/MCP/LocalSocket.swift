import Darwin
import Foundation

/// Conversa entre a ponte e o app, dentro do Mac: uma linha de pedido, uma linha de resposta. Só o mesmo usuário consegue conectar.
public enum LocalSocket {
    public struct Problem: Error { public let text: String }
    static let limit = 1_000_000
    public static var defaultPath: String { NSHomeDirectory() + "/Library/Application Support/Disk Lens/mcp.sock" }

    private static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8), room = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < room else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    private static func with<T>(_ address: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }

    static func prepare(_ descriptor: Int32, seconds: Int) {
        var quiet: Int32 = 1, wait = timeval(tv_sec: seconds, tv_usec: 0)
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &quiet, 4)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
    }

    static func write(_ descriptor: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = send(descriptor, bytes.baseAddress! + sent, bytes.count - sent, 0)
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }

    private static func line(_ descriptor: Int32) -> Data? {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 16_384)
        while data.count <= limit {
            let count = recv(descriptor, &buffer, buffer.count, 0)
            guard count > 0 else { return nil }
            if let end = buffer[..<count].firstIndex(of: 10) { data.append(contentsOf: buffer[..<end]); return data }
            data.append(contentsOf: buffer[..<count])
        }
        return nil
    }

    /// Lado da ponte: manda uma chamada e espera a resposta do app.
    public static func ask(_ path: String, _ tool: String, _ arguments: Data) throws -> ToolReply {
        let closed = Problem(text: "O Disk Lens não respondeu. Peça para a pessoa abrir o app e ligar o Claude em Conexões.")
        guard var address = address(path) else { throw closed }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw closed }
        defer { close(descriptor) }
        prepare(descriptor, seconds: 90)
        guard with(&address, { connect(descriptor, $0, $1) }) == 0 else { throw closed }
        let input = (try? JSONSerialization.jsonObject(with: arguments)) ?? [:]
        var message = try JSONSerialization.data(withJSONObject: ["tool": tool, "arguments": input])
        message.append(10)
        guard write(descriptor, message), let answer = line(descriptor), let value = try? JSONSerialization.jsonObject(with: answer) as? [String: Any], let text = value["text"] as? String else { throw closed }
        return ToolReply(text, isError: value["isError"] as? Bool ?? false)
    }

    /// Lado do app.
    public final class Server: @unchecked Sendable {
        private let descriptor: Int32, path: String, source: DispatchSourceRead

        public init(_ path: String, call: @escaping @Sendable (String, Data) async -> ToolReply) throws {
            guard var address = LocalSocket.address(path) else { throw Problem(text: "O caminho da ponte é longo demais.") }
            let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
            guard descriptor >= 0 else { throw Problem(text: String(cString: strerror(errno))) }
            unlink(path) // sobra de quando o app fechou sem avisar
            // fecha para os outros usuários antes de aceitar conexões; umask mudaria a permissão de tudo o que o app cria nesse instante
            let ready = LocalSocket.with(&address) { bind(descriptor, $0, $1) } == 0 && chmod(path, 0o600) == 0 && listen(descriptor, 8) == 0
            guard ready else { let text = String(cString: strerror(errno)); close(descriptor); throw Problem(text: text) }
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC); _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
            self.descriptor = descriptor; self.path = path
            source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .global(qos: .userInitiated))
            source.setEventHandler {
                let client = accept(descriptor, nil, nil)
                guard client >= 0 else { return }
                _ = fcntl(client, F_SETFL, 0)
                var user: uid_t = 0, group: gid_t = 0
                guard getpeereid(client, &user, &group) == 0, user == getuid() else { close(client); return }
                LocalSocket.prepare(client, seconds: 10)
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let data = LocalSocket.line(client), let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tool = value["tool"] as? String,
                          let arguments = try? JSONSerialization.data(withJSONObject: value["arguments"] as? [String: Any] ?? [:]) else { close(client); return }
                    Task {
                        let reply = await call(tool, arguments)
                        if var answer = try? JSONSerialization.data(withJSONObject: ["text": reply.text, "isError": reply.isError]) { answer.append(10); _ = LocalSocket.write(client, answer) }
                        close(client)
                    }
                }
            }
            source.setCancelHandler { close(descriptor) }
            source.activate()
        }

        public func stop() { if !source.isCancelled { source.cancel(); unlink(path) } }
        deinit { stop() }
    }
}
