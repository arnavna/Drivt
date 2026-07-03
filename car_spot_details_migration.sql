-- ============================================================
--  CAR SPOTS — COLOR + TRIM — ADDITIVE MIGRATION
--  Run this in the Supabase SQL Editor AFTER schema.sql and
--  garage_spotting_migration.sql.
--  Additive only: new nullable columns, nothing modified/dropped.
-- ============================================================

alter table car_spots
  add column if not exists color text;

alter table car_spots
  add column if not exists trim text;
