import DiskLensCore
import Foundation
import Observation

/// A conversa da tela. Fica só na memória: ao fechar o app, some.
@MainActor @Observable
final class Conversation {
    struct Line: Identifiable {
        let id = UUID()
        let role: ChatGPT.Message.Role
        var text: String
        var proposals: [DiskBriefing.Proposal] = []
        var isError = false
    }

    private(set) var lines: [Line] = []
    private(set) var isAnswering = false
    /// propostas que já foram para Revisar
    private(set) var taken: Set<String> = []
    @ObservationIgnored private var task: Task<Void, Never>?

    func send(_ question: String, briefing: DiskBriefing, chat: ChatConnection) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering else { return }
        lines.append(Line(role: .user, text: question))
        // o resumo vai como mensagem comum, não como instrução: nomes de arquivos não mandam na IA
        let messages = [ChatGPT.Message(.user, "Resumo do disco, só dados:\n\(briefing.text)")] + lines.filter { !$0.isError }.suffix(13).map { line in
            ChatGPT.Message(line.role, line.text + (line.proposals.isEmpty ? "" : "\n(Propostas mostradas: \(line.proposals.map(\.title).joined(separator: "; ")))"))
        }
        isAnswering = true
        task = Task {
            var raw = "", answer: Line?
            do {
                for try await piece in chat.reply(DiskBriefing.instructions, messages) {
                    raw += piece
                    let shown = DiskBriefing.visible(raw)
                    if var line = answer { line.text = shown; replace(line); answer = line } else if !shown.isEmpty { let line = Line(role: .assistant, text: shown); lines.append(line); answer = line }
                }
                let reply = briefing.read(raw)
                var line = answer ?? Line(role: .assistant, text: "")
                line.text = reply.text.isEmpty ? (reply.proposals.isEmpty ? "Não consegui responder agora. Tente perguntar de outro jeito." : "Preparei isto para você revisar:") : reply.text
                line.proposals = reply.proposals
                if answer == nil { lines.append(line) } else { replace(line) }
            } catch {
                // uma resposta pela metade não traz propostas
                let problem = (error as? ChatGPTError) ?? .unavailable("")
                if problem != .cancelled { lines.append(Line(role: .assistant, text: problem.text, isError: true)) }
            }
            isAnswering = false
        }
    }

    func stop() { task?.cancel() }
    func clear() { stop(); lines = []; taken = [] }
    func markTaken(_ id: String) { taken.insert(id) }

    private func replace(_ line: Line) {
        if let index = lines.firstIndex(where: { $0.id == line.id }) { lines[index] = line }
    }
}
