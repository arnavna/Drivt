-- ============================================================
--  NOTIFICATION TYPE ENUM VALUES
--
--  `notifications.type` is a native Postgres enum (`notification_type`),
--  currently only valued 'car_spotted'. Adds the 11 new notification
--  types. Split into its own migration because a newly added enum value
--  cannot be referenced in the same transaction that adds it — this file
--  must run (and commit) before 20260715010000_notifications_metadata.sql,
--  which will reference these values.
-- ============================================================

ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'game_won';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'friend_position_change';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'friend_request';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'friend_request_accepted';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'group_invite';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'group_request_accepted';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'game_invite';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'game_invite_accepted';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'spot_liked';
ALTER TYPE notification_type ADD VALUE IF NOT EXISTS 'spot_commented';
