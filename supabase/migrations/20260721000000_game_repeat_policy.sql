-- ============================================================
--  GAMES — STANDARD VS. CHALLENGE REPEAT POLICY
--
--  Standard (the existing, default behavior): a car you've already
--  scanned yourself doesn't earn you points again, but everyone plays
--  independently. Challenge (new): once *any* participant claims a car,
--  it's off-limits to everyone else in the game — first claim wins.
--
--  repeat_policy is denormalized onto game_spot_entries itself (copied
--  from the game at insert time), not just left on games, specifically
--  so the partial unique index below can enforce "first claim wins" for
--  Challenge mode at the database level — a Postgres index can only
--  reference columns of the table it's built on, not a joined table, so
--  a bare index on game_spot_entries alone couldn't condition on
--  games.repeat_policy directly.
-- ============================================================

alter table games add column repeat_policy text not null default 'per_user';
alter table games add constraint games_repeat_policy_check
  check (repeat_policy in ('per_user', 'global'));

alter table game_spot_entries add column repeat_policy text;

-- Backfill: every entry recorded before this migration was necessarily
-- 'per_user' (Challenge mode didn't exist yet), so this is equivalent to
-- just setting them all to 'per_user' — done via the join for
-- correctness/clarity rather than assuming.
update game_spot_entries gse
set repeat_policy = g.repeat_policy
from games g
where g.id = gse.game_id
  and gse.repeat_policy is null;

-- Race-safety for Challenge mode: if two participants submit the same
-- car within moments of each other, only the first insert should
-- succeed — this makes that atomic at the database level instead of
-- trusting a check-then-insert race in application code. Scoped to
-- repeat_policy = 'global' only, so Standard mode still allows multiple
-- different users to each claim the same car independently.
create unique index game_spot_entries_global_unique_car
  on game_spot_entries (game_id, car_definition_id)
  where repeat_policy = 'global' and car_definition_id is not null;
