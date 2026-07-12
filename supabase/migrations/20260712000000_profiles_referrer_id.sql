-- Adds referrer_id to profiles to track which user's invite link brought in
-- a new signup, for the upcoming Universal Links share/invite flow.
--
-- Apply in Supabase SQL editor: Dashboard → SQL editor → New query → Run.

ALTER TABLE profiles
  ADD COLUMN IF NOT EXISTS referrer_id UUID REFERENCES auth.users(id) ON DELETE SET NULL;

-- No new RLS policies needed: profiles already allows the owner to UPDATE
-- their own row, which covers setting referrer_id right after signup via
-- the existing auto-create-profile trigger flow.
