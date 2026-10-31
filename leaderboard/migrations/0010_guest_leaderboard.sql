-- Additive only: existing scores, profiles, cloud saves and accounts remain intact.
CREATE TABLE IF NOT EXISTS leaderboard_guests (
  guest_id TEXT PRIMARY KEY,
  token_sha256 TEXT NOT NULL UNIQUE CHECK(length(token_sha256) = 64),
  name TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
