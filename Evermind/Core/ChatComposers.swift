import Foundation

/// Unsent text is ephemeral. Only a captured message belongs in SQLite.
/// A delayed send completion must not clear newer typing or another chat.
struct ChatComposers {
    private(set) var texts: [UUID: String] = [:]
    private var retries: [UUID: ChatInput] = [:]

    mutating func update(_ text: String, in chat: UUID) {
        texts[chat] = text.isEmpty ? nil : text
        if retries[chat]?.text != text { retries[chat] = nil }
    }

    func input(in chat: UUID, day: String, currency: LedgerCurrency?) -> ChatInput {
        if let retry = retries[chat] { return retry }
        return ChatInput(text: texts[chat] ?? "", day: day, currency: currency, chatID: chat)
    }

    mutating func finish(_ input: ChatInput, succeeded: Bool) {
        guard texts[input.chatID] == input.text else { return }
        if succeeded { update("", in: input.chatID) }
        else { retries[input.chatID] = input }
    }
}
