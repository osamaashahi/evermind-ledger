import Foundation

/// A chat organizes conversation. Currency, payment identity and totals
/// continue to belong to the one ledger.
struct LedgerChat: Identifiable, Equatable, Sendable {
    static let originalID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let id: UUID
    let customTitle: String?

    static func title(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(80))
    }
}

struct ChatSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let preview: String?
    let day: String?
    let pending: Int
    let hasCustomTitle: Bool
}

extension LedgerSnapshot {
    var currentChatMessages: [ChatMessage] {
        messages.filter { $0.input.chatID == activeChatID }
    }

    var chatWaitingForPrice: [ChatPart] {
        currentChatMessages.flatMap(\.parts).filter(\.needsPrice)
    }

    var currentChatTitle: String {
        if let title = chats.first(where: { $0.id == activeChatID })?.customTitle { return title }
        guard let first = messages.first(where: { $0.input.chatID == activeChatID }) else { return "New chat" }
        return LedgerChat.title(first.input.text)
    }

    /// Message order, independent of any backdated purchases. A match deep
    /// in a conversation shows the actual matching sentence in the preview.
    func chatHistory(matching search: String = "") -> [ChatSummary] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let pendingIDs = Set(pending.map(\.id))
        let grouped = Dictionary(grouping: messages, by: { $0.input.chatID })
        var lastIndex = [UUID: Int]()
        for (i, message) in messages.enumerated() { lastIndex[message.input.chatID] = i }
        return chats.sorted {
            lastIndex[$0.id, default: .max] > lastIndex[$1.id, default: .max]
        }.compactMap { chat in
            let turns = grouped[chat.id] ?? []
            let title = chat.customTitle ?? turns.first.map { LedgerChat.title($0.input.text) } ?? "New chat"
            let match = term.isEmpty ? nil : turns.last { $0.input.text.localizedStandardContains(term) }
            guard term.isEmpty || title.localizedStandardContains(term) || match != nil else { return nil }
            let preview = (match ?? turns.last).map { LedgerChat.title($0.input.text) }
            let waiting = turns.reduce(0) { count, message in
                count + message.pendingCount(in: pendingIDs)
            }
            return ChatSummary(id: chat.id, title: title, preview: preview == title ? nil : preview,
                               day: turns.last?.input.day, pending: waiting, hasCustomTitle: chat.customTitle != nil)
        }
    }
}

extension ChatMessage {
    func pendingCount(in drafts: Set<UUID>) -> Int {
        if unfinished { return 1 }
        return parts.filter { $0.needsPrice || $0.operationID.map(drafts.contains) == true }.count
    }
}
