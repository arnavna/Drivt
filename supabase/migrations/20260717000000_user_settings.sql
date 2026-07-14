-- ============================================================
--  USER SETTINGS
--
--  Pulls per-user preference flags off `profiles` (which was accumulating
--  a column per toggle — stats_private, activity_location_enabled, and
--  now three more for notification categories) into a dedicated table,
--  to keep `profiles` itself lean. One row per user; a missing row means
--  "hasn't touched settings yet" and every read path here treats that as
--  the same defaults the old columns had (see each column's DEFAULT).
--
--  Notification category toggles gate exactly the types the app exposes
--  in Settings today — car_spotted, group_invite, and
--  group_request_accepted aren't covered by any toggle and always
--  deliver; see NotificationService.dispatch's category mapping.
-- ============================================================

CREATE TABLE IF NOT EXISTS user_settings (
    user_id                                UUID        PRIMARY KEY REFERENCES profiles(id) ON DELETE CASCADE,
    stats_private                          BOOLEAN     NOT NULL DEFAULT false,
    activity_location_enabled              BOOLEAN     NOT NULL DEFAULT false,
    game_notifications_enabled             BOOLEAN     NOT NULL DEFAULT true,
    friend_notifications_enabled           BOOLEAN     NOT NULL DEFAULT true,
    spot_engagement_notifications_enabled  BOOLEAN     NOT NULL DEFAULT true,
    created_at                             TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at                             TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Backfill: carry forward whatever value each user already had on profiles
-- before those columns are dropped below.
INSERT INTO user_settings (user_id, stats_private, activity_location_enabled)
SELECT id, stats_private, activity_location_enabled FROM profiles
ON CONFLICT (user_id) DO NOTHING;

ALTER TABLE user_settings ENABLE ROW LEVEL SECURITY;

-- Broad read, own write — same trust model `profiles` already uses (see
-- that table's "read for authenticated" / "update own" policies), needed
-- because stats_private is read for arbitrary users (profile preview,
-- see UserService.fetchStatsPrivacy(id:)), not just the signed-in one.
CREATE POLICY "user_settings: read for authenticated" ON user_settings
    FOR SELECT TO authenticated USING (true);

CREATE POLICY "user_settings: insert own" ON user_settings
    FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());

CREATE POLICY "user_settings: update own" ON user_settings
    FOR UPDATE TO authenticated USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());

-- Re-point the one RLS policy that read profiles.stats_private directly.
-- Same "not private" default as before: a user with no user_settings row
-- yet reads as stats_private = false (public), matching the column's old
-- DEFAULT false.
DROP POLICY IF EXISTS "friendships: read if either party has public stats" ON friendships;
CREATE POLICY "friendships: read if either party has public stats" ON friendships
    FOR SELECT TO authenticated USING (
        status = 'accepted'
        AND (
            NOT EXISTS (SELECT 1 FROM user_settings s WHERE s.user_id = friendships.requester_id AND s.stats_private = true)
            OR NOT EXISTS (SELECT 1 FROM user_settings s WHERE s.user_id = friendships.addressee_id AND s.stats_private = true)
        )
    );

ALTER TABLE profiles DROP COLUMN IF EXISTS stats_private;
ALTER TABLE profiles DROP COLUMN IF EXISTS activity_location_enabled;
