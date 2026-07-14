-- ============================================================
--  Move the last map-related profile column, location_sharing_enabled,
--  into user_settings alongside the other per-user toggles (see
--  20260717000000_user_settings). Gates whether a user's spots appear
--  as pins on friends' Crew maps (ActivityService.fetchMapActivities).
--
--  Note: DEFAULT TRUE here, not the old column's DEFAULT FALSE. A
--  missing user_settings row now reads as "sharing on" instead of "off"
--  — a deliberate default flip, called out separately since it changes
--  behavior for any user who never touched the toggle.
-- ============================================================

-- Catch any profile created after 20260717000000_user_settings's one-time
-- backfill and before this migration — without this, that user has no
-- user_settings row for the UPDATE below to land on.
INSERT INTO user_settings (user_id)
SELECT id FROM profiles
ON CONFLICT (user_id) DO NOTHING;

ALTER TABLE user_settings
    ADD COLUMN IF NOT EXISTS location_sharing_enabled BOOLEAN NOT NULL DEFAULT true;

-- Backfill: carry forward whatever value each user already had on profiles
-- before that column is dropped below.
UPDATE user_settings us
SET location_sharing_enabled = p.location_sharing_enabled
FROM profiles p
WHERE us.user_id = p.id;

ALTER TABLE profiles DROP COLUMN IF EXISTS location_sharing_enabled;
