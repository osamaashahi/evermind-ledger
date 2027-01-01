#if canImport(SQLite3)
import Foundation

enum LedgerSchema {
    // "EVLD". The synthetic flat prototype also uses user_version 1, with application_id 0.
    static let applicationID: Int64 = 0x45564c44

    // A missing receipt outcome is a recoverable manual draft. A discarded draft
    // has no revision. Corrections and voids always target the reviewed revision.
    static let v1 = """
        PRAGMA application_id = 1163283524;
        CREATE TABLE currency (
            singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
            code TEXT NOT NULL CHECK (code GLOB '[A-Z][A-Z][A-Z]' AND instr(code, char(0)) = 0),
            scale INTEGER NOT NULL CHECK (scale BETWEEN 0 AND 18),
            UNIQUE(code, scale)
        ) STRICT;

        CREATE TABLE receipts (
            operation_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL CHECK (kind IN ('add', 'edit', 'void')),
            target INTEGER REFERENCES revisions(seq),
            draft TEXT,
            received_ms INTEGER NOT NULL,
            time_zone TEXT NOT NULL,
            locale TEXT NOT NULL,
            CHECK ((kind = 'add') = (target IS NULL)),
            CHECK (CASE WHEN kind = 'void' THEN draft IS NULL
                        ELSE draft IS NOT NULL AND json_valid(draft) END)
        ) STRICT;

        CREATE TABLE discarded (
            operation_id TEXT PRIMARY KEY REFERENCES receipts(operation_id),
            discarded_ms INTEGER NOT NULL
        ) STRICT;

        CREATE TABLE revisions (
            seq INTEGER PRIMARY KEY CHECK (seq > 0),
            operation_id TEXT NOT NULL UNIQUE REFERENCES receipts(operation_id),
            payment_id TEXT NOT NULL REFERENCES receipts(operation_id),
            replaces INTEGER UNIQUE REFERENCES revisions(seq),
            recorded_ms INTEGER NOT NULL,
            paid_day TEXT NOT NULL CHECK (date(paid_day, '+0 days') IS paid_day),
            code TEXT NOT NULL,
            scale INTEGER NOT NULL,
            total_minor INTEGER CHECK (total_minor > 0),
            line_id TEXT,
            CHECK (replaces IS NULL OR replaces < seq),
            CHECK ((line_id IS NULL) = (total_minor IS NULL)),
            FOREIGN KEY (code, scale) REFERENCES currency(code, scale),
            FOREIGN KEY (seq, line_id, total_minor)
                REFERENCES lines(revision, line_id, amount_minor) DEFERRABLE INITIALLY DEFERRED
        ) STRICT;

        -- The deferred reference above requires a matching line by COMMIT.
        -- A void has neither line nor amount. Step 1A supports exactly one line per save.
        CREATE TABLE lines (
            revision INTEGER PRIMARY KEY REFERENCES revisions(seq),
            line_id TEXT NOT NULL,
            raw_label TEXT NOT NULL CHECK (length(trim(raw_label)) > 0 AND instr(raw_label, char(0)) = 0),
            item_key TEXT NOT NULL CHECK (length(trim(item_key)) > 0 AND instr(item_key, char(0)) = 0),
            amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
            quantity_decimal TEXT,
            unit TEXT,
            quoted_minor INTEGER CHECK (quoted_minor > 0),
            price_basis TEXT CHECK (price_basis IN ('each', 'total')),
            UNIQUE(revision, line_id, amount_minor)
        ) STRICT;

        CREATE TRIGGER validate_revision BEFORE INSERT ON revisions BEGIN
            SELECT RAISE(ABORT, 'invalid source') WHERE NOT EXISTS (
                SELECT 1 FROM receipts r WHERE r.operation_id = NEW.operation_id
                    AND r.target IS NEW.replaces
                    AND (r.kind = 'void') = (NEW.line_id IS NULL)
                    AND NOT EXISTS (SELECT 1 FROM discarded d WHERE d.operation_id = r.operation_id)
            );
            SELECT RAISE(ABORT, 'wrong origin') WHERE NEW.replaces IS NULL
                AND NEW.payment_id <> NEW.operation_id;
            SELECT RAISE(ABORT, 'invalid predecessor') WHERE NEW.replaces IS NOT NULL
                AND NOT EXISTS (
                    SELECT 1 FROM revisions p WHERE p.seq = NEW.replaces
                        AND p.payment_id = NEW.payment_id AND p.line_id IS NOT NULL
                        AND (NEW.line_id IS NULL OR NEW.line_id = p.line_id)
                );
        END;
        CREATE TRIGGER revision_order AFTER INSERT ON revisions
        WHEN NEW.seq < (SELECT max(seq) FROM revisions)
        BEGIN SELECT RAISE(ABORT, 'out of order'); END;

        CREATE TRIGGER validate_line BEFORE INSERT ON lines
        WHEN NOT EXISTS (
            SELECT 1 FROM revisions p WHERE p.seq = NEW.revision
                AND p.line_id = NEW.line_id AND p.total_minor = NEW.amount_minor
        )
        BEGIN SELECT RAISE(ABORT, 'wrong line'); END;

        CREATE TRIGGER validate_discard BEFORE INSERT ON discarded
        WHEN NOT EXISTS (SELECT 1 FROM receipts WHERE operation_id = NEW.operation_id AND kind = 'add')
          OR EXISTS (SELECT 1 FROM revisions WHERE operation_id = NEW.operation_id)
        BEGIN SELECT RAISE(ABORT, 'already decided'); END;

        CREATE VIEW pending AS
            SELECT r.operation_id, r.draft, r.rowid AS arrival FROM receipts r
            WHERE r.kind = 'add'
              AND NOT EXISTS (SELECT 1 FROM revisions p WHERE p.operation_id = r.operation_id)
              AND NOT EXISTS (SELECT 1 FROM discarded d WHERE d.operation_id = r.operation_id);

        CREATE VIEW active_purchases AS
            SELECT p.payment_id, l.line_id, p.seq, l.raw_label, p.total_minor, p.code, p.scale, p.paid_day
            FROM revisions p JOIN lines l ON l.revision = p.seq
            WHERE NOT EXISTS (SELECT 1 FROM revisions n WHERE n.replaces = p.seq);

        CREATE TRIGGER lock_receipt BEFORE UPDATE ON receipts BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER keep_receipt BEFORE DELETE ON receipts BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER lock_revision BEFORE UPDATE ON revisions BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER keep_revision BEFORE DELETE ON revisions BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER lock_line BEFORE UPDATE ON lines BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER keep_line BEFORE DELETE ON lines BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER lock_discard BEFORE UPDATE ON discarded BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER keep_discard BEFORE DELETE ON discarded BEGIN SELECT RAISE(ABORT,'immutable'); END;
        PRAGMA user_version = 1;
        """

    // Rebuild only the single-row preference table. Reinsert the old code under
    // the same parent table name before commit so every revision retains its FK.
    // defer_foreign_keys resets automatically on commit or rollback.
    static let v2 = """
        PRAGMA defer_foreign_keys = ON;
        CREATE TEMP TABLE previous_choice AS SELECT singleton, code, scale FROM currency;
        DROP TABLE currency;
        CREATE TABLE currency (
            code TEXT PRIMARY KEY CHECK (code GLOB '[A-Z][A-Z][A-Z]' AND instr(code, char(0)) = 0),
            scale INTEGER NOT NULL CHECK (scale BETWEEN 0 AND 18),
            UNIQUE(code, scale)
        ) STRICT;
        INSERT INTO currency(code, scale) SELECT code, scale FROM previous_choice;

        CREATE TABLE default_currency (
            singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
            code TEXT NOT NULL REFERENCES currency(code)
        ) STRICT;
        INSERT INTO default_currency SELECT singleton, code FROM previous_choice;
        DROP TABLE temp.previous_choice;

        CREATE TABLE ledger_identity (
            singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
            token TEXT NOT NULL CHECK (length(token) = 32 AND token NOT GLOB '*[^0-9a-f]*')
        ) STRICT;
        INSERT INTO ledger_identity VALUES (1, lower(hex(randomblob(16))));
        CREATE TRIGGER lock_identity BEFORE UPDATE ON ledger_identity BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER keep_identity BEFORE DELETE ON ledger_identity BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER lock_scale BEFORE UPDATE ON currency BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER keep_scale BEFORE DELETE ON currency BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TRIGGER keep_default BEFORE DELETE ON default_currency BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE VIEW unfinished_receipts AS
            SELECT r.operation_id FROM receipts r
            WHERE NOT EXISTS (SELECT 1 FROM revisions p WHERE p.operation_id = r.operation_id)
              AND NOT EXISTS (SELECT 1 FROM discarded d WHERE d.operation_id = r.operation_id);
        CREATE TRIGGER protect_drafts BEFORE UPDATE ON default_currency
        WHEN EXISTS (SELECT 1 FROM unfinished_receipts)
        BEGIN SELECT RAISE(ABORT,'unfinished draft'); END;

        -- New purchases use the current default. Corrections and voids keep
        -- the original currency, even after a preference change.
        CREATE TRIGGER validate_currency BEFORE INSERT ON revisions BEGIN
            SELECT RAISE(ABORT, 'wrong currency') WHERE NEW.code IS NOT (
                CASE WHEN NEW.replaces IS NULL THEN (SELECT code FROM default_currency)
                     ELSE (SELECT code FROM revisions WHERE seq = NEW.replaces) END
            );
        END;
        """

    static let v3 = """
        CREATE TABLE chat_messages (
            id TEXT PRIMARY KEY,
            input TEXT NOT NULL CHECK (json_valid(input) AND json_extract(input, '$.id') IS id),
            received_ms INTEGER NOT NULL,
            time_zone TEXT NOT NULL,
            bound_code TEXT REFERENCES currency(code),
            state TEXT NOT NULL CHECK (state IN ('received','processing','review','number','posted','question','discarded','linked')),
            attempt TEXT UNIQUE,
            query TEXT CHECK (query IS NULL OR json_valid(query)),
            CHECK ((state = 'processing') = (attempt IS NOT NULL)),
            CHECK ((state = 'question') = (query IS NOT NULL))
        ) STRICT;
        CREATE TRIGGER protect_message BEFORE UPDATE ON chat_messages
        WHEN OLD.id IS NOT NEW.id OR OLD.input IS NOT NEW.input OR OLD.received_ms IS NOT NEW.received_ms
          OR OLD.time_zone IS NOT NEW.time_zone OR (OLD.bound_code IS NOT NULL AND OLD.bound_code IS NOT NEW.bound_code)
          OR (OLD.state IN ('posted','question','discarded','linked') AND
              (NEW.state IS NOT OLD.state OR NEW.query IS NOT OLD.query))
        BEGIN SELECT RAISE(ABORT,'immutable message'); END;
        CREATE TRIGGER keep_message BEFORE DELETE ON chat_messages BEGIN SELECT RAISE(ABORT,'immutable'); END;

        CREATE TABLE chat_parts (
            id TEXT PRIMARY KEY,
            message_id TEXT NOT NULL REFERENCES chat_messages(id),
            position INTEGER NOT NULL CHECK (position >= 0),
            item TEXT NOT NULL CHECK (length(trim(item)) > 0),
            evidence TEXT CHECK (evidence IS NULL OR json_valid(evidence)),
            operation_id TEXT UNIQUE REFERENCES receipts(operation_id),
            reply_id TEXT UNIQUE,
            reply_text TEXT,
            number_message TEXT UNIQUE REFERENCES chat_messages(id),
            discarded INTEGER NOT NULL DEFAULT 0 CHECK (discarded IN (0,1)),
            UNIQUE(message_id, position),
            CHECK ((reply_id IS NULL) = (reply_text IS NULL)),
            CHECK (reply_id IS NULL OR operation_id IS NOT NULL),
            CHECK (number_message IS NULL OR reply_id IS NOT NULL)
        ) STRICT;
        CREATE TRIGGER protect_part BEFORE UPDATE ON chat_parts
        WHEN OLD.id IS NOT NEW.id OR OLD.item IS NOT NEW.item OR OLD.position IS NOT NEW.position
          OR OLD.message_id IS NOT NEW.message_id OR OLD.evidence IS NOT NEW.evidence OR OLD.discarded = 1
          OR (OLD.reply_id IS NOT NULL AND (OLD.reply_id IS NOT NEW.reply_id OR
              OLD.reply_text IS NOT NEW.reply_text OR OLD.number_message IS NOT NEW.number_message))
          OR (OLD.operation_id IS NOT NULL AND NEW.operation_id IS NOT OLD.operation_id AND NOT EXISTS (
              SELECT 1 FROM receipts r JOIN discarded d ON d.operation_id = OLD.operation_id
              WHERE r.operation_id = NEW.operation_id AND json_extract(r.draft,'$.priorDraftID') = OLD.operation_id))
        BEGIN SELECT RAISE(ABORT,'closed part'); END;
        CREATE TRIGGER keep_part BEFORE DELETE ON chat_parts BEGIN SELECT RAISE(ABORT,'immutable'); END;
        CREATE TABLE confirmed_labels (item_key TEXT PRIMARY KEY) STRICT;

        -- A reply made after a preference change still belongs to the
        -- original purchase. Ordinary new entries use today's default.
        DROP TRIGGER validate_currency;
        CREATE TRIGGER validate_currency BEFORE INSERT ON revisions BEGIN
            SELECT RAISE(ABORT, 'wrong currency') WHERE NEW.code IS NOT (
                CASE WHEN NEW.replaces IS NULL THEN coalesce(
                    (SELECT m.bound_code FROM chat_parts p JOIN chat_messages m ON p.message_id = m.id
                     WHERE p.operation_id = NEW.operation_id AND p.discarded = 0),
                    (SELECT code FROM default_currency))
                ELSE (SELECT code FROM revisions WHERE seq = NEW.replaces) END
            );
        END;
        """

    // Suggestions have no operation ID. Only a review can own a pending
    // attempt or a completed prediction, and never both.
    static let v4 = """
        ALTER TABLE chat_messages ADD COLUMN suggestion_attempt TEXT
          CHECK (suggestion_attempt IS NULL OR state='review');
        ALTER TABLE chat_messages ADD COLUMN v13_prediction TEXT
          CHECK (v13_prediction IS NULL OR
                 (state='review' AND suggestion_attempt IS NULL AND json_valid(v13_prediction)));
        """

    // The generated key uses the immutable capture, including on replay.
    // Existing messages predate threadID and belong to the original chat.
    static let v5 = """
        CREATE TABLE chats (
            id TEXT PRIMARY KEY,
            title TEXT CHECK (title IS NULL OR length(trim(title)) > 0)
        ) STRICT;
        INSERT INTO chats(id) VALUES('\(LedgerChat.originalID.uuidString)');
        CREATE TABLE chat_selection (
            singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
            chat_id TEXT NOT NULL REFERENCES chats(id)
        ) STRICT;
        INSERT INTO chat_selection VALUES(1,'\(LedgerChat.originalID.uuidString)');
        ALTER TABLE chat_messages ADD COLUMN chat_id TEXT GENERATED ALWAYS AS
            (coalesce(json_extract(input, '$.threadID'),'\(LedgerChat.originalID.uuidString)'))
            VIRTUAL REFERENCES chats(id);
        CREATE INDEX messages_by_chat ON chat_messages(chat_id);
        CREATE TRIGGER check_reply_chat BEFORE UPDATE OF number_message ON chat_parts
        WHEN NEW.number_message IS NOT NULL AND
             (SELECT chat_id FROM chat_messages WHERE id=NEW.message_id) IS NOT
             (SELECT chat_id FROM chat_messages WHERE id=NEW.number_message)
        BEGIN SELECT RAISE(ABORT, 'different chat'); END;
        """

    // Old questions have a scope but no recoverable answer. Only a new
    // transition to question may write an answer, in the very same UPDATE.
    static let v6 = """
        ALTER TABLE chat_messages ADD COLUMN answer TEXT
          CHECK (answer IS NULL OR (state='question' AND json_valid(answer)));
        CREATE TRIGGER seal_answer BEFORE UPDATE ON chat_messages
        WHEN (OLD.state='question' AND OLD.answer IS NOT NEW.answer)
          OR (OLD.state!='question' AND NEW.state='question' AND NEW.answer IS NULL)
        BEGIN SELECT RAISE(ABORT,'missing or replaced answer'); END;
        CREATE TRIGGER capture_first BEFORE INSERT ON chat_messages
        WHEN NEW.state='question'
        BEGIN SELECT RAISE(ABORT,'capture question first'); END;
        """

    // A void can now have exactly one successor: a faithful restoration of
    // the purchase it removed. There are no updates to existing records.
    static let v7 = """
        DROP TRIGGER validate_revision;
        CREATE TRIGGER validate_revision BEFORE INSERT ON revisions BEGIN
            SELECT RAISE(ABORT, 'invalid source') WHERE NOT EXISTS (
                SELECT 1 FROM receipts r WHERE r.operation_id = NEW.operation_id
                    AND r.target IS NEW.replaces
                    AND (r.kind = 'void') = (NEW.line_id IS NULL)
                    AND NOT EXISTS (SELECT 1 FROM discarded d WHERE d.operation_id = r.operation_id)
            );
            SELECT RAISE(ABORT, 'wrong origin') WHERE NEW.replaces IS NULL
                AND NEW.payment_id <> NEW.operation_id;
            SELECT RAISE(ABORT, 'invalid predecessor') WHERE NEW.replaces IS NOT NULL
                AND NOT EXISTS (
                    SELECT 1 FROM revisions p WHERE p.seq = NEW.replaces AND p.payment_id = NEW.payment_id
                        AND (
                            (p.line_id IS NOT NULL AND (NEW.line_id IS NULL OR NEW.line_id = p.line_id))
                            OR (p.line_id IS NULL AND EXISTS (
                                SELECT 1 FROM revisions old WHERE old.seq = p.replaces
                                    AND old.line_id = NEW.line_id AND old.total_minor = NEW.total_minor
                                    AND old.paid_day = NEW.paid_day AND old.code = NEW.code AND old.scale = NEW.scale
                            ))
                        )
                );
        END;

        CREATE TRIGGER validate_restored_line BEFORE INSERT ON lines
        WHEN EXISTS (
            SELECT 1 FROM revisions r JOIN revisions v ON v.seq = r.replaces
            WHERE r.seq = NEW.revision AND v.line_id IS NULL AND NOT EXISTS (
                SELECT 1 FROM lines prior WHERE prior.revision = v.replaces
                    AND prior.raw_label = NEW.raw_label AND prior.item_key = NEW.item_key
                    AND prior.quantity_decimal IS NEW.quantity_decimal AND prior.unit IS NEW.unit
                    AND prior.quoted_minor IS NEW.quoted_minor AND prior.price_basis IS NEW.price_basis
            )
        )
        BEGIN SELECT RAISE(ABORT, 'changed restoration'); END;
        """

    // Corrections to an open item must never rewrite the captured text,
    // interpreted evidence or immutable receipts. Pricing consumes this row.
    static let v8 = """
        CREATE TABLE pending_details (
            part_id TEXT PRIMARY KEY REFERENCES chat_parts(id) ON DELETE CASCADE,
            item TEXT NOT NULL CHECK (length(trim(item)) > 0),
            quantity TEXT,
            paid_day TEXT NOT NULL CHECK (date(paid_day, '+0 days') IS paid_day)
        ) STRICT;
        """

    // Only open, corrected items need dedicated columns. Posted purchases
    // and their revisions carry optional labels in the existing draft JSON.
    static let v9 = """
        ALTER TABLE pending_details ADD COLUMN shop TEXT;
        ALTER TABLE pending_details ADD COLUMN variety TEXT;
        """

    static let migrations = [Migration(version: 2, sql: v2), Migration(version: 3, sql: v3),
                             Migration(version: 4, sql: v4), Migration(version: 5, sql: v5),
                             Migration(version: 6, sql: v6), Migration(version: 7, sql: v7),
                             Migration(version: 8, sql: v8), Migration(version: 9, sql: v9)]

    struct Migration: Sendable {
        let version: Int64
        let sql: String
    }

    static func validate(_ database: SQLiteDatabase, latest: Int64) throws -> Int64 {
        let version = try database.integer("PRAGMA user_version")
        guard try database.integer("PRAGMA application_id") == applicationID,
              version >= 1, version <= latest,
              try database.integer("""
                  SELECT count(*) FROM sqlite_schema WHERE type = 'trigger' AND name IN (
                    'validate_revision','revision_order','validate_line','validate_discard',
                    'lock_receipt','keep_receipt','lock_revision','keep_revision',
                    'lock_line','keep_line','lock_discard','keep_discard')
                  """) == 12 else { throw LedgerError.unsupported }
        try database.script("""
            SELECT operation_id, kind, target, draft, received_ms, time_zone, locale FROM receipts LIMIT 0;
            SELECT operation_id, discarded_ms FROM discarded LIMIT 0;
            SELECT code, scale FROM currency LIMIT 0;
            SELECT revision, line_id, item_key, raw_label, amount_minor, quantity_decimal,
                   unit, quoted_minor, price_basis FROM lines LIMIT 0;
            SELECT operation_id, payment_id, line_id, total_minor, seq, replaces, recorded_ms,
                   paid_day, code, scale FROM revisions LIMIT 0;
            SELECT * FROM active_purchases LIMIT 0;
            SELECT * FROM pending LIMIT 0;
            """)
        if version == 1 {
            try database.script("SELECT singleton FROM currency LIMIT 0;")
        } else {
            try database.script("""
                SELECT singleton, code FROM default_currency LIMIT 0;
                SELECT operation_id FROM unfinished_receipts LIMIT 0;
                """)
            guard try database.integer("""
                SELECT count(*) FROM sqlite_schema WHERE type = 'trigger' AND name IN (
                    'lock_scale', 'keep_scale', 'keep_default', 'protect_drafts', 'validate_currency',
                    'lock_identity', 'keep_identity')
                """) == 7,
                  try database.integer("SELECT length(token) FROM ledger_identity WHERE singleton = 1") == 32,
                  try database.integer("""
                      SELECT (SELECT count(*) FROM default_currency) = EXISTS(SELECT 1 FROM currency)
                      """) == 1
            else { throw LedgerError.unsupported }
        }
        if version >= 3 {
            try database.script("""
                SELECT id,input,received_ms,time_zone,bound_code,state,attempt,query FROM chat_messages LIMIT 0;
                SELECT id,message_id,position,item,evidence,operation_id,reply_id,reply_text,number_message,discarded
                    FROM chat_parts LIMIT 0;
                SELECT item_key FROM confirmed_labels LIMIT 0;
                """)
            guard try database.integer("""
                SELECT count(*) FROM sqlite_schema WHERE type = 'trigger' AND name IN (
                    'protect_message', 'keep_message', 'protect_part', 'keep_part')
                """) == 4 else { throw LedgerError.unsupported }
        }
        if version >= 4 {
            try database.script("SELECT suggestion_attempt,v13_prediction FROM chat_messages LIMIT 0;")
        }
        if version >= 5 {
            try database.script("SELECT id,title FROM chats LIMIT 0; SELECT chat_id FROM chat_messages LIMIT 0;")
            guard try database.integer("SELECT count(*) FROM chat_selection WHERE singleton=1") == 1,
                  try database.integer("SELECT count(*) FROM sqlite_schema WHERE type='trigger' AND name='check_reply_chat'") == 1
            else { throw LedgerError.unsupported }
        }
        if version >= 6 {
            try database.script("SELECT answer FROM chat_messages LIMIT 0;")
            guard try database.integer("""
                SELECT count(*) FROM sqlite_schema WHERE type='trigger' AND name IN ('seal_answer','capture_first')
                """) == 2 else { throw LedgerError.unsupported }
        }
        if version >= 7 {
            guard try database.integer("""
                SELECT count(*) FROM sqlite_schema WHERE type='trigger' AND name='validate_restored_line'
                """) == 1 else { throw LedgerError.unsupported }
        }
        if version >= 8 {
            try database.script("SELECT part_id,item,quantity,paid_day FROM pending_details LIMIT 0;")
            guard try database.integer("""
                SELECT count(*) FROM pending_details d JOIN chat_parts p ON p.id=d.part_id
                WHERE p.operation_id IS NOT NULL OR p.discarded=1
                """) == 0 else { throw LedgerError.damaged }
        }
        if version >= 9 {
            try database.script("SELECT shop,variety FROM pending_details LIMIT 0;")
        }
        guard try database.strings("PRAGMA quick_check") == ["ok"],
              try database.integer("SELECT count(*) FROM pragma_foreign_key_check") == 0
        else { throw LedgerError.damaged }
        return version
    }

    static func upgrade(_ database: SQLiteDatabase, migrations: [Migration],
                        beforeCommit: (() throws -> Void)? = nil) throws {
        var version = try validate(database, latest: migrations.last?.version ?? 1)
        for migration in migrations where migration.version > version {
            guard migration.version == version + 1 else { throw LedgerError.unsupported }
            try database.transaction {
                try database.script(migration.sql)
                try database.script("PRAGMA user_version = \(migration.version)")
                _ = try validate(database, latest: migration.version)
                try beforeCommit?()
            }
            version = migration.version
        }
    }
}
#endif
