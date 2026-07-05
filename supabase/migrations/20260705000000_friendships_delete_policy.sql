-- ============================================================
--  FRIENDSHIPS — ADD DELETE POLICY (UNFRIEND)
--
--  `friendships` has RLS enabled with SELECT/INSERT/UPDATE policies (the
--  request → accept/decline lifecycle all reuse a single row via `status`
--  updates), but no DELETE policy ever existed — nothing in the app deleted
--  a friendship until the Garage stats "remove friend" flow. With RLS on
--  and no DELETE policy, Postgres rejects every delete by matching zero
--  rows *without raising an error*, so the client saw a false success and
--  the friend reappeared on the next fetch.
--
--  One row covers both directions of a friendship (requester/addressee),
--  so either party may remove it — deleting that single row unfriends both.
--  Additive only: no table shape changes.
-- ============================================================

create policy "friendships: requester or addressee deletes"
  on friendships for delete to authenticated using (
    requester_id = auth.uid()
    or addressee_id = auth.uid()
  );
