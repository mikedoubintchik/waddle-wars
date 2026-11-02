-- Additive and backwards-compatible: older web clients remain unclassified.
-- Native platform labels are sufficient to classify their existing events.
ALTER TABLE analytics_events ADD COLUMN surface TEXT
 CHECK (surface IS NULL OR
        (platform = 'web' AND surface IN ('website','web_app')) OR
        (platform IN ('ios','android') AND surface = platform));
UPDATE analytics_events SET surface = platform WHERE platform IN ('ios','android');

CREATE INDEX analytics_events_surface_date ON analytics_events(surface,received_at);

-- Same opt-in identity and 90-day inactivity policy as the existing cohort.
-- Separate keys prevent website and game visits sharing first-seen dates.
CREATE TABLE analytics_surface_installations (
 surface TEXT NOT NULL CHECK(surface IN ('website','web_app','ios','android')),
 install_id TEXT NOT NULL,
 first_seen TEXT NOT NULL,
 last_seen TEXT NOT NULL,
 PRIMARY KEY (surface, install_id)
);
CREATE INDEX analytics_surface_installations_last_seen ON analytics_surface_installations(last_seen);

-- Preserve known native first-seen history without guessing legacy web surface.
INSERT INTO analytics_surface_installations (surface,install_id,first_seen,last_seen)
 SELECT platform,install_id,first_seen,last_seen FROM analytics_installations
 WHERE platform IN ('ios','android');
