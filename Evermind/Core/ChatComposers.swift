import Foundation

/// Unsent text is ephemeral. Only a captured message belongs in SQLite.
/// A delayed send completion must not clear newer typing or another chat.
struct ChatComposers {
    private(set) var texts: [UUID: String] = [:]
    private var retries: [UUID: ChatInput] = [:]

    private var formats: [UUID: AmountFormat] = [:]
    private var days: [UUID: String] = [:]

    mutating func update(_ text: String, in chat: UUID, day: String? = nil, format: AmountFormat? = nil) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            days[chat] = nil
            formats[chat] = nil
        } else {
            if days[chat] == nil { days[chat] = day }
            if formats[chat] == nil { formats[chat] = format ?? AmountFormat() }
        }
        texts[chat] = text.isEmpty ? nil : text
        if retries[chat]?.text != text { retries[chat] = nil }
    }

    func input(in chat: UUID, day: String, currency: LedgerCurrency?) -> ChatInput {
        if let retry = retries[chat] {
            if retry.currency == currency { return retry }
            // A different currency changes the meaning of the amount, not
            // the original civil day or the decimal separators in the draft.
            return ChatInput(text: retry.text, day: retry.day, format: retry.format, currency: currency, chatID: chat)
        }
        return ChatInput(text: texts[chat] ?? "", day: day,
                         format: formats[chat] ?? AmountFormat(), currency: currency, chatID: chat)
    }

    // Pin the purchase day at first input, even across navigation or midnight.
    // Questions and offers continue to use the actual civil day.
    func journalInput(in snapshot: LedgerSnapshot, selected: String, today: String) -> ChatInput {
        let id = snapshot.activeChatID
        let base = input(in: id, day: today, currency: snapshot.currency)
        let day = days[id] ?? selected
        guard day != today, retries[id] == nil else { return base }
        if case .query = ConversationParser.journalRoute(base, known: snapshot.knownNames) { return base }
        if DaybookLanguage.offer(base) != nil { return base }
        return input(in: id, day: day, currency: snapshot.currency)
    }

    mutating func moveDraft(in chat: UUID, to day: String) {
        guard texts[chat] != nil else { return }
        retries[chat] = nil
        days[chat] = day
    }

    mutating func finish(_ input: ChatInput, succeeded: Bool) {
        guard texts[input.chatID] == input.text else { return }
        if succeeded { update("", in: input.chatID) }
        else { retries[input.chatID] = input }
    }
}
