ALTER TABLE newsletter_subscribers ADD COLUMN welcome_sent_at TEXT;
ALTER TABLE newsletter_subscribers ADD COLUMN last_digest_at TEXT;

CREATE INDEX IF NOT EXISTS idx_newsletter_drip
  ON newsletter_subscribers(status, confirmed_at, welcome_sent_at, last_digest_at);
