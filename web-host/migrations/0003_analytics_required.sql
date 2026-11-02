-- Preserve existing rows and constraints while extending the legacy wire-mode
-- column. 'required' records publisher policy, never fictional player consent.
-- Execute this migration atomically through the migration runner/D1 batch.
CREATE TABLE analytics_events_required (
 event_id TEXT PRIMARY KEY,
 received_at TEXT NOT NULL,
 event TEXT NOT NULL,
 session_id TEXT NOT NULL,
 install_id TEXT,
 consent TEXT NOT NULL CHECK(consent IN ('anonymous','retention','required')),
 platform TEXT NOT NULL CHECK(platform IN ('web','ios','android')),
 build TEXT NOT NULL,
 environment TEXT NOT NULL CHECK(environment = 'production'),
 run_id TEXT, mode TEXT, source TEXT, medium TEXT, campaign TEXT, placement TEXT, destination TEXT,
 duration_ms INTEGER, distance REAL, score INTEGER, fish INTEGER, reason TEXT, code TEXT, product TEXT,
 surface TEXT CHECK(surface IS NULL OR
   (platform = 'web' AND surface IN ('website','web_app')) OR
   (platform IN ('ios','android') AND surface = platform)),
 CHECK ((consent IN ('retention','required') AND install_id IS NOT NULL) OR
        (consent = 'anonymous' AND install_id IS NULL))
);
INSERT INTO analytics_events_required
 (event_id,received_at,event,session_id,install_id,consent,platform,build,environment,
  run_id,mode,source,medium,campaign,placement,destination,duration_ms,distance,score,fish,reason,code,product,surface)
 SELECT event_id,received_at,event,session_id,install_id,consent,platform,build,environment,
  run_id,mode,source,medium,campaign,placement,destination,duration_ms,distance,score,fish,reason,code,product,surface
 FROM analytics_events;
DROP TABLE analytics_events;
ALTER TABLE analytics_events_required RENAME TO analytics_events;
CREATE INDEX analytics_events_date ON analytics_events(received_at);
CREATE INDEX analytics_events_cohort ON analytics_events(install_id,received_at) WHERE install_id IS NOT NULL;
CREATE INDEX analytics_events_session ON analytics_events(session_id,event);
CREATE INDEX analytics_events_surface_date ON analytics_events(surface,received_at);
