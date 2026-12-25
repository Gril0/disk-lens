import Foundation

/// Recebe a volta do navegador. Escuta só em 127.0.0.1, só durante o login, e só aceita o caminho combinado.
final class CallbackServer: @unchecked Sendable {
    let port: UInt16
    var redirect: String { "http://127.0.0.1:\(port)\(OAuth.callbackPath)" }
    private let socket: Int32, lock = NSLock()
    private var closed = false

    init(preferred: UInt16 = 1455) throws {
        for candidate in [preferred, 0] {
            let descriptor = Darwin.socket(AF_INET, SOCK_STREAM, 0)
            guard descriptor >= 0 else { continue }
            var address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
            address.sin_len = UInt8(length); address.sin_family = sa_family_t(AF_INET); address.sin_port = candidate.bigEndian
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC); _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
            let ready = withUnsafeMutablePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, length) == 0 && listen(descriptor, 8) == 0 && getsockname(descriptor, $0, &length) == 0 }
            }
            if ready { socket = descriptor; port = UInt16(bigEndian: address.sin_port); return }
            Darwin.close(descriptor)
        }
        throw ChatGPTError.noPort
    }

    deinit { stop() }

    func stop() { lock.withLock { if !closed { closed = true; Darwin.close(socket) } } }

    /// Espera a volta com o `state` certo. Pedidos com outro valor são recusados e a espera continua,
    /// para uma página qualquer não conseguir derrubar o login.
    func wait(state: String, seconds: Double = 300) async throws -> [String: String] {
        let limit = Date.now.addingTimeInterval(seconds)
        defer { stop() }
        while Date.now < limit {
            do { try await Task.sleep(for: .milliseconds(60)) } catch { throw ChatGPTError.cancelled }
            let client = accept(socket, nil, nil)
            guard client >= 0 else { continue }
            defer { Darwin.close(client) }
            guard let target = Self.request(client) else { continue }
            guard target.split(separator: "?").first.map(String.init) == OAuth.callbackPath else { Self.answer(client, 404, "Página não encontrada", ""); continue }
            let query = OAuth.query(target)
            guard query["state"] == state else { Self.answer(client, 400, "Pedido desconhecido", "Volte ao Disk Lens e tente de novo."); continue }
            let worked = query["error"] == nil
            Self.answer(client, 200, worked ? "Tudo certo" : "Login não autorizado", "Pode fechar esta página e voltar ao Disk Lens.")
            return query
        }
        throw ChatGPTError.timedOut
    }

    /// Lê só a primeira linha do pedido: "GET /auth/callback?… HTTP/1.1".
    private static func request(_ client: Int32) -> String? {
        _ = fcntl(client, F_SETFL, 0)
        var wait = timeval(tv_sec: 2, tv_usec: 0), quiet: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &quiet, 4)
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < 32_768, data.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[..<count])
        }
        let parts = String(decoding: data, as: UTF8.self).split(separator: "\r\n").first?.split(separator: " ") ?? []
        return parts.count == 3 && parts[0] == "GET" ? String(parts[1]) : nil
    }

    private static func answer(_ client: Int32, _ status: Int, _ title: String, _ detail: String) {
        let page = "<!doctype html><html lang=\"pt-BR\"><meta charset=\"utf-8\"><title>Disk Lens</title><body style=\"font:17px -apple-system,sans-serif;text-align:center;padding-top:18vh;color-scheme:light dark\"><h1>\(title)</h1><p>\(detail)</p>"
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Security-Policy: default-src 'none'; style-src 'unsafe-inline'\r\n\r\n"
        let bytes = Array((head + page).utf8)
        _ = bytes.withUnsafeBytes { send(client, $0.baseAddress, bytes.count, 0) }
        shutdown(client, SHUT_WR)
    }
}
