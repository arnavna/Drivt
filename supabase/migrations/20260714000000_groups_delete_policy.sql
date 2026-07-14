-- ============================================================
--  GROUPS — OWNER DELETE POLICY
--
--  `groups` (Assets/sql/group_migration.sql — applied directly, not
--  through the tracked migration system, hence this living separately)
--  has RLS enabled with SELECT and INSERT policies, but no DELETE
--  policy at all — per the RLS gotcha, that means a DELETE on `groups`
--  currently matches zero rows for every user, silently no-op'ing
--  rather than throwing. `group_members`/`group_invites` already
--  cascade-delete off `groups(id)` (ON DELETE CASCADE), so no further
--  cleanup is needed once a delete actually succeeds.
-- ============================================================

DROP POLICY IF EXISTS "group_owner_delete" ON groups;
CREATE POLICY "group_owner_delete" ON groups
    FOR DELETE USING (owner_id = auth.uid());
