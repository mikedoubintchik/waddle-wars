-- One short-lived website-click handoff. Existing events remain unattributed.
-- Deploy before the worker begins writing referral_id.
ALTER TABLE analytics_events ADD COLUMN referral_id TEXT;
CREATE INDEX analytics_events_referral ON analytics_events(referral_id, received_at)
  WHERE referral_id IS NOT NULL;
