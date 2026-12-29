-- An automatic save cites the source itself. A clarification cites the reply.
-- Bind the target the user saw. A competing edit must force fresh review.
INSERT INTO decisions(proposal_id, evidence_id, decided_ms, action, replaces,
                      item_key, paid_day, currency, amount_minor)
VALUES (:proposal_id, :evidence_id, :decided_ms, :action, :replaces,
        :item_key, :paid_day, :currency, :amount_minor);
