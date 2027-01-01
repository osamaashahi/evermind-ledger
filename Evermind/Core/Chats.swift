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

extension LedgerSnapshot {
    var currentChatMessages: [ChatMessage] {
        messages.filter { $0.input.chatID == activeChatID }
    }
}

extension ChatMessage {
    var automaticTitle: String {
        guard !parts.isEmpty else { return LedgerChat.title(input.text) }
        let labels = parts.prefix(3).map(\.item).joined(separator: ", ")
        return LedgerChat.title(labels + (parts.count > 3 ? "…" : ""))
    }
}
