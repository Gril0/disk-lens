import DiskLensCore
import Foundation

// Ponte MCP do Disk Lens: lê pedidos na entrada, repassa ao app por um socket local e escreve as respostas.
// Não lê o disco e não tem permissão nenhuma: tudo passa pelo app.
let path = ProcessInfo.processInfo.environment["DISK_LENS_SOCKET"] ?? LocalSocket.defaultPath
let server = MCPServer(version: Bundle.main.object(forInfoDictionaryKey: "DiskLensVersion") as? String ?? "dev") { tool, arguments in
    do { return try LocalSocket.ask(path, tool, arguments) } catch { return ToolReply((error as? LocalSocket.Problem)?.text ?? "O Disk Lens não respondeu.", isError: true) }
}
while let line = readLine() {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
    guard var answer = await server.respond(to: Data(line.utf8)).body else { continue }
    answer.append(10)
    FileHandle.standardOutput.write(answer)
}
