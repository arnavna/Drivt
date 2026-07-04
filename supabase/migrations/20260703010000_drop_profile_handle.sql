-- Cleans up a stray `handle` column added by an earlier, unreleased pass at
-- onboarding. The app has always used `profiles.username` (already unique)
-- for this — `handle` was a duplicate that never shipped. Guarded with
-- `if exists` in case this never made it past a local migration.
alter table public.profiles
  drop column if exists handle;
