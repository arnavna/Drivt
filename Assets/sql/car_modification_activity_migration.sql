-- Adds a 'modification_added' activity type so adding a mod to a car shows
-- up in the Home feed, same as car_added / car_spotted.
--
-- Apply in Supabase SQL editor: Dashboard → SQL editor → New query → Run.
-- Run each statement separately — ALTER TYPE ... ADD VALUE cannot run
-- inside the same transaction block as a statement that uses the new value.

ALTER TYPE activity_type ADD VALUE IF NOT EXISTS 'modification_added';

-- activities: optional pointer to the modification, mirroring car_id /
-- car_spot_id / drive_id. Nullable — only set when type = 'modification_added'.
ALTER TABLE activities
  ADD COLUMN IF NOT EXISTS car_modification_id UUID REFERENCES car_modifications(id) ON DELETE CASCADE;

-- No new RLS policy needed: activities already allows the actor to INSERT
-- their own rows, and the FK just constrains the pointer.
