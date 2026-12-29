-- Apply once to a fresh store. The owner verifies user_version before migrating.
-- Every connection must enable foreign_keys and recursive_triggers before use.
BEGIN IMMEDIATE;

-- A durable receipt comes first. Absence of a processing record means retry.
CREATE TABLE messages (
    id TEXT PRIMARY KEY CHECK (length(id) > 0),
    thread_id TEXT NOT NULL CHECK (length(thread_id) > 0),
    body TEXT NOT NULL CHECK (length(body) > 0),
    received_ms INTEGER NOT NULL,
    time_zone TEXT NOT NULL CHECK (length(time_zone) > 0),
    locale TEXT NOT NULL CHECK (length(locale) > 0),
    reply_to TEXT REFERENCES proposals(id)
) STRICT;

-- Insert once in the same transaction as all parts, including for zero-part
-- messages such as a question. A conflicting retry must roll back as a unit.
CREATE TABLE processed (
    message_id TEXT PRIMARY KEY REFERENCES messages(id)
) STRICT;

-- One submission can contain multiple independent expenses. A proposal carries
-- hints for review. Only a decision below can contribute to spending.
CREATE TABLE proposals (
    id TEXT PRIMARY KEY CHECK (length(id) > 0),
    message_id TEXT NOT NULL REFERENCES processed(message_id) DEFERRABLE INITIALLY DEFERRED,
    part INTEGER NOT NULL CHECK (part >= 0),
    item_key TEXT CHECK (length(trim(item_key)) > 0 AND instr(item_key, char(0)) = 0),
    paid_day TEXT CHECK (date(paid_day, '+0 days') IS paid_day),
    expected_revision INTEGER REFERENCES decisions(seq),
    reason TEXT NOT NULL CHECK (length(reason) > 0),
    UNIQUE (message_id, part)
) STRICT;

-- seq establishes local recording order. paid_day is the purchase's local date.
-- A correction appends a full replacement. Voids remain in the chain. Discard
-- closes a proposal without changing the purchase it may have targeted.
CREATE TABLE decisions (
    seq INTEGER PRIMARY KEY,
    proposal_id TEXT NOT NULL UNIQUE REFERENCES proposals(id),
    evidence_id TEXT NOT NULL REFERENCES processed(message_id) DEFERRABLE INITIALLY DEFERRED,
    decided_ms INTEGER NOT NULL,
    action TEXT NOT NULL CHECK (action IN ('save','void','discard')),
    replaces INTEGER UNIQUE REFERENCES decisions(seq),
    item_key TEXT,
    paid_day TEXT,
    currency TEXT,
    amount_minor INTEGER,
    CHECK (replaces IS NULL OR replaces < seq),
    CHECK (CASE action
        WHEN 'void' THEN replaces IS NOT NULL
        WHEN 'discard' THEN replaces IS NULL
        ELSE 1 END),
    CHECK (CASE WHEN action = 'save' THEN
        item_key IS NOT NULL AND length(trim(item_key)) > 0 AND instr(item_key, char(0)) = 0
        AND paid_day IS NOT NULL AND date(paid_day, '+0 days') IS paid_day
        AND currency IS NOT NULL AND instr(currency, char(0)) = 0 AND currency GLOB '[A-Z][A-Z][A-Z]'
        AND amount_minor IS NOT NULL AND amount_minor > 0
    ELSE item_key IS NULL AND paid_day IS NULL AND currency IS NULL AND amount_minor IS NULL END)
) STRICT;

CREATE INDEX purchases_by_day ON decisions(paid_day, item_key) WHERE action = 'save';
CREATE INDEX purchases_by_item ON decisions(item_key, paid_day) WHERE action = 'save';

CREATE TRIGGER seal_parts BEFORE INSERT ON proposals
WHEN EXISTS (SELECT 1 FROM processed WHERE message_id = NEW.message_id)
  OR EXISTS (SELECT 1 FROM messages WHERE id = NEW.message_id AND reply_to IS NOT NULL)
BEGIN
    SELECT RAISE(ABORT, 'processed messages and replies cannot create proposals');
END;

-- A draft may target only a live purchase. At decision time UNIQUE(replaces)
-- checks again in case another correction won while the user was reviewing.
CREATE TRIGGER check_target BEFORE INSERT ON proposals
WHEN NEW.expected_revision IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM decisions d WHERE d.seq = NEW.expected_revision AND d.action = 'save'
    AND NOT EXISTS (SELECT 1 FROM decisions next WHERE next.replaces = d.seq)
)
BEGIN
    SELECT RAISE(ABORT, 'stale edit');
END;

CREATE TRIGGER check_decision BEFORE INSERT ON decisions
BEGIN
    SELECT RAISE(ABORT, 'changed target') WHERE NEW.action != 'discard'
        AND NEW.replaces IS NOT (SELECT expected_revision FROM proposals WHERE id = NEW.proposal_id);
    -- Evidence must be consumed with its processing marker. A delayed reply
    -- is bound to one proposal and cannot be reused to close a newer one.
    SELECT RAISE(ABORT, 'reused evidence') WHERE EXISTS
        (SELECT 1 FROM processed WHERE message_id = NEW.evidence_id);
    SELECT RAISE(ABORT, 'wrong reply target') WHERE
        NEW.evidence_id IS NOT (SELECT message_id FROM proposals WHERE id = NEW.proposal_id)
        AND NEW.proposal_id IS NOT (SELECT reply_to FROM messages WHERE id = NEW.evidence_id);
    -- Replies cannot close a question from a different conversation. A fresh
    -- correction can target a purchase from any thread through expected_revision.
    SELECT RAISE(ABORT, 'wrong conversation') WHERE
        (SELECT thread_id FROM messages WHERE id = NEW.evidence_id) IS NOT
        (SELECT m.thread_id FROM messages m JOIN proposals p ON p.message_id = m.id
         WHERE p.id = NEW.proposal_id);
END;

-- Even a caller that supplies an explicit sequence cannot rewrite past answers.
CREATE TRIGGER recording_order AFTER INSERT ON decisions
WHEN NEW.seq < 1 OR EXISTS (SELECT 1 FROM decisions WHERE seq > NEW.seq)
BEGIN
    SELECT RAISE(ABORT, 'non-monotonic decision');
END;

CREATE TRIGGER keep_message BEFORE UPDATE ON messages BEGIN SELECT RAISE(ABORT,'immutable message'); END;
CREATE TRIGGER keep_processing BEFORE UPDATE ON processed BEGIN SELECT RAISE(ABORT,'immutable status'); END;
CREATE TRIGGER keep_proposal BEFORE UPDATE ON proposals BEGIN SELECT RAISE(ABORT,'immutable proposal'); END;
CREATE TRIGGER keep_decision BEFORE UPDATE ON decisions BEGIN SELECT RAISE(ABORT,'immutable decision'); END;
CREATE TRIGGER keep_message_history BEFORE DELETE ON messages BEGIN SELECT RAISE(ABORT,'immutable message'); END;
CREATE TRIGGER keep_processing_history BEFORE DELETE ON processed BEGIN SELECT RAISE(ABORT,'immutable status'); END;
CREATE TRIGGER keep_proposal_history BEFORE DELETE ON proposals BEGIN SELECT RAISE(ABORT,'immutable proposal'); END;
CREATE TRIGGER keep_decision_history BEFORE DELETE ON decisions BEGIN SELECT RAISE(ABORT,'immutable decision'); END;

PRAGMA user_version = 1;
COMMIT;
