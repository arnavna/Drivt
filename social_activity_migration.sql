-- ============================================================
--  SOCIAL & ACTIVITY — ADDITIVE MIGRATION
--  Run in the Supabase SQL Editor AFTER schema.sql.
--  Everything here is additive. Nothing in schema.sql is modified.
-- ============================================================

-- Add social and game event types to the activity feed enum.
-- ADD VALUE IF NOT EXISTS is safe to re-run.
alter type activity_type add value if not exists 'friend_accepted';
alter type activity_type add value if not exists 'game_won';
alter type activity_type add value if not exists 'game_progress';
