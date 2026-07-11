-- `games` and `game_participants` had no DELETE policy from the original
-- games migration (RLS enabled, no policy = reject all deletes) — the
-- Active Game screen is adding "Delete Game" (creator) / "Leave Game"
-- (participant), so both need one now.
--
-- game_participants/game_spot_entries already cascade-delete off
-- games(id) on delete cascade, and activities.game_id sets to null, so a
-- creator delete cleans up on its own — no extra statements needed here.

create policy "games: creator deletes"
  on games for delete to authenticated using (
    creator_id = auth.uid()
  );

create policy "game_participants: self deletes own"
  on game_participants for delete to authenticated using (
    user_id = auth.uid()
  );
