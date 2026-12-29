-- Follow an answer's exact revision back to its original message. The latest
-- live head may have changed since the answer was displayed.
WITH RECURSIVE chain(seq) AS (
    SELECT seq FROM decisions WHERE seq = :revision
    UNION ALL
    SELECT d.replaces FROM decisions d JOIN chain ON d.seq = chain.seq
    WHERE d.replaces IS NOT NULL
)
SELECT d.seq, d.action, d.decided_ms, d.item_key, d.paid_day, d.currency,
       d.amount_minor, p.message_id, p.part, m.body AS original_text,
       d.evidence_id, e.body AS evidence_text
FROM chain JOIN decisions d USING (seq)
JOIN proposals p ON p.id = d.proposal_id
JOIN messages m ON m.id = p.message_id
JOIN messages e ON e.id = d.evidence_id
ORDER BY d.seq DESC;
