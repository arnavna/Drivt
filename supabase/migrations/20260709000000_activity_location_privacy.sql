-- Per-user "activity location" preference: when true, the user's own
-- car_spotted activity rows show their already-vague "City, ST" location
-- label (see LocationService — this was never a precise coordinate to
-- begin with) in friends' Home feeds. Defaults to false — off until the
-- user opts in, matching the location_sharing_enabled convention below.
--
-- Distinct from location_sharing_enabled: that one gates exact spot pins
-- on the Crew map; this one only ever gates the existing vague label,
-- and never exposes anything more precise than it already did.
alter table profiles
  add column if not exists activity_location_enabled boolean not null default false;

-- No new RLS policies needed: profiles already allows the owner to
-- update their own row, and the columns this gates are already readable
-- by any authenticated user via the existing Home-feed query.
