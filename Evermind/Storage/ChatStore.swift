#if canImport(SQLite3)
import Foundation

extension LedgerStore {
    func chats() throws -> [LedgerChat] {
        try database.rows("SELECT id,coalesce(title,'') FROM chats ORDER BY rowid DESC") { row in
            let title = try row.text(1)
            return try LedgerChat(id: row.id(0), customTitle: title.isEmpty ? nil : title)
        }
    }

    func selectedChat() throws -> UUID {
        guard let id = try database.rows("SELECT chat_id FROM chat_selection", read: { try $0.id(0) }).first
        else { throw LedgerError.damaged }
        return id
    }

    /// Avoid a history full of empty conversations. A blank chat with
    /// unsent text in the composer must remain separately addressable.
    func newChat(keepingDrafts drafts: Set<UUID> = []) throws -> LedgerSnapshot {
        try database.transaction {
            let empty = try database.rows("""
                SELECT id FROM chats WHERE title IS NULL
                    AND NOT EXISTS (SELECT 1 FROM chat_messages WHERE chat_id=chats.id)
                ORDER BY rowid DESC
                """) { try $0.id(0) }
            let id: UUID
            if let reusable = empty.first(where: { !drafts.contains($0) }) {
                id = reusable
            } else {
                id = UUID()
                try database.insert("INSERT INTO chats(id) VALUES(?)", [.id(id)])
            }
            try database.execute("UPDATE chat_selection SET chat_id=?", [.id(id)])
            return try readSnapshot()
        }
    }

    func selectChat(_ id: UUID) throws -> LedgerSnapshot {
        try database.transaction {
            guard try chats().contains(where: { $0.id == id }) else { throw LedgerError.conflict }
            try database.execute("UPDATE chat_selection SET chat_id=?", [.id(id)])
            return try readSnapshot()
        }
    }

    func renameChat(_ id: UUID, title: String) throws -> LedgerSnapshot {
        try database.transaction {
            let value = LedgerChat.title(title)
            guard try chats().contains(where: { $0.id == id }),
                  !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { throw LedgerError.conflict }
            try database.execute("UPDATE chats SET title=? WHERE id=?", [value.isEmpty ? .null : .text(value), .id(id)])
            return try readSnapshot()
        }
    }
}
#endif
