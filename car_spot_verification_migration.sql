-- ============================================================
--  CAR SPOTS — AI VERIFICATION + ANTI-CHEAT SCORING — ADDITIVE MIGRATION
--  Run this in the Supabase SQL Editor AFTER schema.sql,
--  garage_spotting_migration.sql, and car_spot_details_migration.sql.
--  Additive only: new columns, nothing modified/dropped.
--
--  verification_status mirrors recognize-car's classification of the spot
--  photo ('verified' | 'uncertain' | 'toy_or_model' | 'not_car'), or
--  'manual' when the user hand-edited fields away from a confident AI
--  guess, or recognition never ran. counts_for_points is the materialized
--  "does this spot earn game points" flag — leaderboard/challenge queries
--  should filter on it directly rather than re-deriving the rule from
--  verification_status + ai_confidence each time.
-- ============================================================

alter table car_spots
  add column if not exists verification_status text;

alter table car_spots
  add column if not exists ai_confidence double precision;

alter table car_spots
  add column if not exists counts_for_points boolean not null default false;
