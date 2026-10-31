CREATE TABLE IF NOT EXISTS analytics_events (
 event_id TEXT PRIMARY KEY,
 received_at TEXT NOT NULL,
 event TEXT NOT NULL,
 session_id TEXT NOT NULL,
 install_id TEXT,
 consent TEXT NOT NULL CHECK(consent IN ('anonymous','retention')),
 platform TEXT NOT NULL CHECK(platform IN ('web','ios','android')),
 build TEXT NOT NULL,
 environment TEXT NOT NULL CHECK(environment = 'production'),
 run_id TEXT, mode TEXT, source TEXT, medium TEXT, campaign TEXT, placement TEXT, destination TEXT,
 duration_ms INTEGER, distance REAL, score INTEGER, fish INTEGER, reason TEXT, code TEXT, product TEXT,
 CHECK ((consent = 'retention' AND install_id IS NOT NULL) OR (consent = 'anonymous' AND install_id IS NULL))
);
CREATE INDEX IF NOT EXISTS analytics_events_date ON analytics_events(received_at);
CREATE INDEX IF NOT EXISTS analytics_events_cohort ON analytics_events(install_id, received_at) WHERE install_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS analytics_events_session ON analytics_events(session_id, event);
CREATE TABLE IF NOT EXISTS analytics_commerce (
 event_id TEXT PRIMARY KEY,
 received_at TEXT NOT NULL,
 outcome TEXT NOT NULL CHECK(outcome IN ('purchase_verified','refund')),
 provider TEXT NOT NULL CHECK(provider IN ('apple','google','stripe','revenuecat_apple','revenuecat_google','revenuecat_web')),
 product TEXT NOT NULL,
 amount_minor INTEGER CHECK(amount_minor >= 0),
 currency TEXT,
 platform TEXT NOT NULL CHECK(platform IN ('ios','android','web')),
 build TEXT NOT NULL,
 CHECK ((amount_minor IS NULL AND currency IS NULL) OR (amount_minor IS NOT NULL AND currency IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS analytics_commerce_date ON analytics_commerce(received_at);

-- First observed after retention consent, not an App Store install date.
-- Reset when local ID is cleared or after 90 days without an event.
CREATE TABLE IF NOT EXISTS analytics_installations (
 platform TEXT NOT NULL CHECK(platform IN ('web','ios','android')),
 install_id TEXT NOT NULL,
 first_seen TEXT NOT NULL,
 last_seen TEXT NOT NULL,
 PRIMARY KEY (platform, install_id)
);
CREATE INDEX IF NOT EXISTS analytics_installations_last_seen ON analytics_installations(last_seen);
