-- One statement gives a consistent snapshot. Bind :items to a JSON array of
-- distinct canonical item keys ([] = all), :start_day inclusive, :end_day
-- exclusive. NULL day bounds are open. :through is NULL for a live answer or
-- a previously observed commit watermark for confirmed history only.
WITH
wanted(item_key) AS (SELECT DISTINCT value FROM json_each(:items)),
matched AS (
    SELECT d.seq, d.item_key, d.paid_day, d.currency, d.amount_minor,
           p.message_id, p.part, d.evidence_id
    FROM decisions d JOIN proposals p ON p.id = d.proposal_id
    WHERE d.action = 'save'
      AND (:through IS NULL OR d.seq <= :through)
      -- Inspect successors even if they fall outside the requested dates/items.
      AND NOT EXISTS (
          SELECT 1 FROM decisions next WHERE next.replaces = d.seq
            AND (:through IS NULL OR next.seq <= :through)
      )
      AND (:start_day IS NULL OR d.paid_day >= :start_day)
      AND (:end_day IS NULL OR d.paid_day < :end_day)
      AND (NOT EXISTS (SELECT 1 FROM wanted) OR d.item_key IN wanted)
),
open_parts AS (
    SELECT p.* FROM proposals p
    LEFT JOIN decisions old ON old.seq = p.expected_revision
    WHERE :through IS NULL
      AND NOT EXISTS (SELECT 1 FROM decisions d WHERE d.proposal_id = p.id)
      -- Either side of an edit could affect the answer. Unknowns stay visible.
      AND ((
          (:start_day IS NULL OR p.paid_day IS NULL OR p.paid_day >= :start_day)
          AND (:end_day IS NULL OR p.paid_day IS NULL OR p.paid_day < :end_day)
          AND (p.item_key IS NULL OR NOT EXISTS (SELECT 1 FROM wanted) OR p.item_key IN wanted)
      ) OR (
          old.seq IS NOT NULL
          AND (:start_day IS NULL OR old.paid_day >= :start_day)
          AND (:end_day IS NULL OR old.paid_day < :end_day)
          AND (NOT EXISTS (SELECT 1 FROM wanted) OR old.item_key IN wanted)
      ))
)
-- Separate result kinds prevent double-counting. Totals and citations use the
-- same matched IDs. An empty answer has no subtotal row, never an invented zero.
SELECT 'snapshot' AS kind, coalesce(:through, max(seq), 0) AS revision,
       NULL AS item_key, NULL AS paid_day, NULL AS currency, NULL AS amount_minor,
       NULL AS message_id, NULL AS part, NULL AS evidence_id FROM decisions
UNION ALL
SELECT 'subtotal', NULL, NULL, NULL, currency, sum(amount_minor), NULL, NULL, NULL
FROM matched GROUP BY currency
UNION ALL
SELECT 'purchase', seq, item_key, paid_day, currency, amount_minor, message_id, part, evidence_id
FROM matched
UNION ALL
SELECT 'missing', NULL, w.item_key, NULL, NULL, NULL, NULL, NULL, NULL
FROM wanted w WHERE NOT EXISTS (SELECT 1 FROM matched m WHERE m.item_key = w.item_key)
UNION ALL
SELECT 'pending', expected_revision, item_key, paid_day, NULL, NULL, message_id, part, NULL
FROM open_parts
UNION ALL
SELECT 'unprocessed', NULL, NULL, NULL, NULL, NULL, m.id, NULL, NULL
FROM messages m WHERE :through IS NULL
  AND NOT EXISTS (SELECT 1 FROM processed WHERE message_id = m.id);
