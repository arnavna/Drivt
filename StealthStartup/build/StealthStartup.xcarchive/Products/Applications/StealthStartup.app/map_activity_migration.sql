-- Adds optional vague-location columns to activities and an opt-in sharing
-- flag to profiles, enabling the Crew map feature.
--
-- Apply in Supabase SQL editor: Dashboard → SQL editor → New query → Run.

-- activities: optional lat/lng for future non-spot activity types.
-- For car_spotted activities the map joins through car_spots; these columns
-- are reserved for drive_logged / car_added if sharing is added later.
ALTER TABLE activities
  ADD COLUMN IF NOT EXISTS latitude  DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS longitude DOUBLE PRECISION;

-- profiles: opt-in flag controlling whether a user's spots appear on friends'
-- Crew maps. Defaults to false — users must explicitly enable sharing.
ALTER TABLE profiles
  ADD COLUMN IF NOT EXISTS location_sharing_enabled BOOLEAN NOT NULL DEFAULT false;

-- No new RLS policies needed:
--   • profiles already allows the owner to UPDATE their own row.
--   • activities already allows the actor to INSERT their own rows.
