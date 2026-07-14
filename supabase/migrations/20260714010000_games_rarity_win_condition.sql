-- ============================================================
--  GAMES — REPLACE "FIRST TO A SPECIFIC CAR" WITH "FIRST TO A RARITY"
--
--  Product decision: swap, not add alongside -- 'first_to_specific_car'
--  is dropped from the selectable win conditions entirely, replaced by
--  'first_to_rarity' (the name originally sketched in the foundation
--  migration's own comment, before it shipped with just the car-target
--  version). Confirmed zero existing `games` rows use
--  'first_to_specific_car' before writing this, so this is a clean
--  constraint swap, not a data migration.
--
--  `target_rarity_tier` already exists on `games` (added in the
--  foundation migration, always unused until now) -- no new column
--  needed, just the check constraints and the allowed win_condition
--  value.
-- ============================================================

alter table games drop constraint if exists games_win_condition_check;
alter table games add constraint games_win_condition_check check (win_condition in (
  'most_points_by_end_time', 'first_to_rarity'
));

alter table games drop constraint if exists games_first_to_car_requires_target;
alter table games add constraint games_first_to_rarity_requires_target check (
  win_condition <> 'first_to_rarity' or target_rarity_tier is not null
);
