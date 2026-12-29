-- Last statement of processing the message, including a zero-expense question.
INSERT INTO processed(message_id) VALUES (:message_id);
