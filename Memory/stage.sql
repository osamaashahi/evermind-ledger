-- One part per distinct purchase or requested change. Unknown hints are NULL.
INSERT INTO proposals(id, message_id, part, item_key, paid_day, expected_revision, reason)
VALUES (:id, :message_id, :part, :item_key, :paid_day, :expected_revision, :reason);
