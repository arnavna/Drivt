-- ============================================================
--  GAME SPOT ENTRIES — DENORMALIZE car_definition_id
--
--  game_spot_entries only ever stored spot_id, requiring a join through
--  car_spots to know which catalog car an entry represents. Needed
--  directly on this table for two reasons:
--  1. The new repeat-prevention check (GameProgressService.qualifies)
--     needs "which cars has this user already claimed in this game,"
--     queried once up front per active-games batch — cheap and simple
--     against a plain column, not a join.
--  2. A future competitive-mode uniqueness constraint ("first claim on
--     this car wins, game-wide") can only be expressed as a Postgres
--     unique index on columns of this same table — a unique index can't
--     span a join to car_spots.
--
--  Nullable: a verified spot with no catalog match still earns a flat
--  fallback point and is eligible for most_points_by_end_time games (see
--  GameProgressService.isSpotEligibleForGames/pointBreakdown) -- there's
--  nothing to dedupe against for those, so they're simply exempt from
--  the repeat check, never blocked by it.
-- ============================================================

alter table game_spot_entries
  add column car_definition_id uuid references car_definitions(id);

-- Backfill any existing rows (from games already played) so the repeat
-- check has correct data for entries recorded before this migration.
update game_spot_entries
set car_definition_id = car_spots.car_definition_id
from car_spots
where car_spots.id = game_spot_entries.spot_id
  and game_spot_entries.car_definition_id is null;
