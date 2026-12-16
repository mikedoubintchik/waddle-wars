CREATE TABLE IF NOT EXISTS newsletter_subscribers (
  email_hash TEXT PRIMARY KEY,
  email TEXT NOT NULL,
  status TEXT NOT NULL CHECK(status IN ('pending', 'subscribed', 'unsubscribed')),
  source TEXT NOT NULL DEFAULT 'website',
  confirm_token TEXT NOT NULL UNIQUE,
  unsubscribe_token TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL,
  confirmed_at TEXT,
  unsubscribed_at TEXT,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_newsletter_status
  ON newsletter_subscribers(status, updated_at);
