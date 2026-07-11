-- Adds game context to `activities` so a game_won row can be joined back
-- to the game (and, from there, game_participants) for the Home feed's
-- "X won a game with Y, Z, and others" card. Mirrors the existing
-- car_id/car_spot_id/car_modification_id FK-per-activity-type pattern —
-- see car_modification_activity_migration.sql for precedent.
--
-- Nullable: only game_won rows populate it; every other activity type
-- (including the pre-existing game_progress rows, which this feed no
-- longer surfaces) leaves it null.
alter table activities
  add column if not exists game_id uuid references games(id) on delete set null;

create index if not exists idx_activities_game on activities (game_id);

-- No new RLS policy needed: activities' existing SELECT policy is
-- row-level (self or accepted friend as actor), not column-level, so it
-- already covers this new column for any row it already allows reading.
