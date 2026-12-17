-- Coarse 2-letter country code from Cloudflare edge for web surfaces only.
-- Native iOS/Android rows remain NULL to preserve existing store privacy disclosures.
ALTER TABLE analytics_events ADD COLUMN country TEXT
  CHECK (country IS NULL OR (length(country) = 2 AND country = upper(country)));
CREATE INDEX IF NOT EXISTS analytics_events_country_date
  ON analytics_events(country, received_at) WHERE country IS NOT NULL;
