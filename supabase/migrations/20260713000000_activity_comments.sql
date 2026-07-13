-- ============================================================
--  ACTIVITY COMMENTS
--
--  One row per comment on an `activities` feed post. Same shape as
--  `spot_likes_migration` (see spot_likes.sql) — a proper child table
--  rather than a counter/array column, so RLS can scope "you may only
--  touch your own row" and we can answer "who commented" for the UI.
--
--  Visibility mirrors the Home feed itself: a user may read/insert a
--  comment on an activity only if they are the activity's actor or have
--  an accepted friendship with the actor, so comments never leak to
--  someone who couldn't otherwise see the post in their feed.
--
--  Body is capped at 150 characters, enforced here (not just client-side)
--  so a client bug can't slip a longer comment past the UI limit.
-- ============================================================

CREATE TABLE IF NOT EXISTS activity_comments (
    id          UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    activity_id UUID        NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
    user_id     UUID        NOT NULL REFERENCES profiles(id)   ON DELETE CASCADE,
    body        TEXT        NOT NULL CHECK (char_length(body) BETWEEN 1 AND 150),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS activity_comments_activity_id_idx ON activity_comments (activity_id);
CREATE INDEX IF NOT EXISTS activity_comments_user_id_idx ON activity_comments (user_id);

ALTER TABLE activity_comments ENABLE ROW LEVEL SECURITY;

-- Shared "may p_user_id see/comment on this activity" check (self, or an
-- accepted friend of the actor), reused by the SELECT and INSERT policies
-- below. SECURITY DEFINER so the check itself isn't gated by the caller's
-- own RLS on activities/friendships — it only ever returns a boolean, never
-- rows. Same pattern as spot_likes_can_access.
CREATE OR REPLACE FUNCTION activity_comments_can_access(p_activity_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM activities a
    WHERE a.id = p_activity_id
      AND (
        a.actor_id = p_user_id
        OR EXISTS (
          SELECT 1 FROM friendships f
          WHERE f.status = 'accepted'
            AND (
              (f.requester_id = p_user_id AND f.addressee_id = a.actor_id)
              OR (f.addressee_id = p_user_id AND f.requester_id = a.actor_id)
            )
        )
      )
  );
$$;

-- Read: self or an accepted friend of the actor
CREATE POLICY "activity_comments: friends read" ON activity_comments
    FOR SELECT TO authenticated USING (
        activity_comments_can_access(activity_id, auth.uid())
    );

-- Insert: only your own comment, and only on an activity you're allowed to see
CREATE POLICY "activity_comments: friends insert own" ON activity_comments
    FOR INSERT TO authenticated WITH CHECK (
        user_id = auth.uid()
        AND activity_comments_can_access(activity_id, auth.uid())
    );

-- Delete: only your own comment
CREATE POLICY "activity_comments: delete own" ON activity_comments
    FOR DELETE TO authenticated USING (
        user_id = auth.uid()
    );
