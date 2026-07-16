-- ============================================================
--  SPOT STREAKS
--
--  Tracks a running "consecutive days spotted" streak per user, kept as a
--  maintained counter on user_settings (not computed live) so it's cheap
--  to read from the spot confirmation screen. Any successfully posted
--  spot counts, regardless of rarity/verification status.
--
--  Day boundaries are fixed to America/New_York (not true per-user local
--  time — no timezone is captured from the device today) so DST is
--  handled correctly without adding a new column.
-- ============================================================

ALTER TABLE user_settings ADD COLUMN IF NOT EXISTS current_streak INTEGER NOT NULL DEFAULT 0;
ALTER TABLE user_settings ADD COLUMN IF NOT EXISTS last_spot_date DATE;

CREATE OR REPLACE FUNCTION update_spot_streak() RETURNS TRIGGER AS $$
DECLARE
    spot_date DATE := (NEW.spotted_at AT TIME ZONE 'America/New_York')::date;
BEGIN
    INSERT INTO user_settings (user_id, current_streak, last_spot_date)
    VALUES (NEW.spotter_id, 1, spot_date)
    ON CONFLICT (user_id) DO UPDATE SET
        current_streak = CASE
            -- Already logged a spot today — streak doesn't change.
            WHEN user_settings.last_spot_date = spot_date THEN user_settings.current_streak
            -- Picked up exactly where yesterday left off — extend it.
            WHEN user_settings.last_spot_date = spot_date - 1 THEN user_settings.current_streak + 1
            -- No prior date, or a gap of 2+ days — start over at 1.
            ELSE 1
        END,
        last_spot_date = spot_date,
        updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_update_spot_streak ON car_spots;
CREATE TRIGGER trg_update_spot_streak
    AFTER INSERT ON car_spots
    FOR EACH ROW EXECUTE FUNCTION update_spot_streak();
