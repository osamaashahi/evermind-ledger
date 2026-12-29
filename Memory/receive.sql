-- A retry preserves the original clock, locale, and time zone even after travel.
-- Reusing an ID for different content hits the immutable-message trigger.
INSERT INTO messages(id, thread_id, body, received_ms, time_zone, locale, reply_to)
VALUES (:id, :thread_id, :body, :received_ms, :time_zone, :locale, :reply_to)
ON CONFLICT(id) DO UPDATE SET body = excluded.body
WHERE messages.thread_id <> excluded.thread_id OR messages.body <> excluded.body
   OR messages.reply_to IS NOT excluded.reply_to;
