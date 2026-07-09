-- ============================================================
--  SPOT LIKES
--
--  One row per (spot, liker) — lets friends like a `car_spots` row from the
--  Garage "Spotted" tab. A `likes_count` column on `car_spots` can't safely
--  track *who* liked (no way to dedupe/toggle without a race, no way to
--  answer "did I already like this" for the UI), and RLS can't scope "you
--  may only touch your own entry" inside a counter/array column the way it
--  can a row's `user_id`. A proper child table fixes both — same shape as
--  `car_modifications_migration.sql`.
--
--  Visibility is friends-only: a user may read/insert a like on a spot only
--  if they spotted it themselves or have an accepted friendship with the
--  spotter, so like counts/state never leak to someone who couldn't
--  otherwise see the spot.
-- ============================================================

CREATE TABLE IF NOT EXISTS spot_likes (
    id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    spot_id    UUID        NOT NULL REFERENCES car_spots(id) ON DELETE CASCADE,
    user_id    UUID        NOT NULL REFERENCES profiles(id)  ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (spot_id, user_id)
);

CREATE INDEX IF NOT EXISTS spot_likes_spot_id_idx ON spot_likes (spot_id);
CREATE INDEX IF NOT EXISTS spot_likes_user_id_idx ON spot_likes (user_id);

ALTER TABLE spot_likes ENABLE ROW LEVEL SECURITY;

-- Shared "may p_user_id see/like this spot" check (self, or an accepted
-- friend of the spotter), reused by the SELECT and INSERT policies below.
-- SECURITY DEFINER so the check itself isn't gated by the caller's own RLS
-- on car_spots/friendships — it only ever returns a boolean, never rows.
CREATE OR REPLACE FUNCTION spot_likes_can_access(p_spot_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM car_spots cs
    WHERE cs.id = p_spot_id
      AND (
        cs.spotter_id = p_user_id
        OR EXISTS (
          SELECT 1 FROM friendships f
          WHERE f.status = 'accepted'
            AND (
              (f.requester_id = p_user_id AND f.addressee_id = cs.spotter_id)
              OR (f.addressee_id = p_user_id AND f.requester_id = cs.spotter_id)
            )
        )
      )
  );
$$;

-- Read: self or an accepted friend of the spotter
CREATE POLICY "spot_likes: friends read" ON spot_likes
    FOR SELECT TO authenticated USING (
        spot_likes_can_access(spot_id, auth.uid())
    );

-- Insert: only your own like, and only on a spot you're allowed to see
CREATE POLICY "spot_likes: friends insert own" ON spot_likes
    FOR INSERT TO authenticated WITH CHECK (
        user_id = auth.uid()
        AND spot_likes_can_access(spot_id, auth.uid())
    );

-- Delete: only your own like (unliking)
CREATE POLICY "spot_likes: delete own" ON spot_likes
    FOR DELETE TO authenticated USING (
        user_id = auth.uid()
    );
