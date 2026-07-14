-- ============================================================
--  NOTIFICATIONS METADATA
--
--  Extends `notifications` (id, user_id, actor_id, type,
--  car_spot_id, is_read, created_at) to support 11 new notification types
--  via a JSONB `metadata` column, instead of one nullable FK column per
--  type. `car_spot_id` is folded into metadata (car_spotted rows only)
--  and dropped.
--
--  `activities` is untouched by this migration — it remains the Home
--  feed / Crew Map / realtime content table for car_spotted + game_won
--  posts. `notifications` is the separate per-user inbox.
-- ============================================================

ALTER TABLE notifications ADD COLUMN IF NOT EXISTS metadata JSONB NOT NULL DEFAULT '{}'::jsonb;

-- Backfill existing car_spotted rows before dropping car_spot_id.
UPDATE notifications
SET metadata = jsonb_build_object('car_spot_id', car_spot_id)
WHERE type = 'car_spotted' AND car_spot_id IS NOT NULL;

ALTER TABLE notifications DROP COLUMN IF EXISTS car_spot_id;

-- No CHECK constraint needed here: `type` is already the native
-- `notification_type` enum (extended to all 13 values by
-- 20260715000000_notification_type_enum_values.sql, which must run
-- before this file), so Postgres enforces valid values structurally.

-- Feed pagination: "this user's notifications, newest first".
CREATE INDEX IF NOT EXISTS notifications_user_created_idx
  ON notifications (user_id, created_at DESC);

-- Unread badge count / "mark all read".
CREATE INDEX IF NOT EXISTS notifications_user_unread_idx
  ON notifications (user_id, is_read) WHERE is_read = false;

-- TTL purge job's WHERE clauses (see purge_stale_notifications) scan by
-- created_at without a user_id filter.
CREATE INDEX IF NOT EXISTS notifications_created_at_idx ON notifications (created_at);
