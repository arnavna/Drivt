-- realtime_enable_migration.sql
--
-- REQUIRED before realtime subscriptions will fire in the app.
-- Run this once in the Supabase SQL Editor, OR enable the tables
-- through the dashboard: Database → Replication → Realtime → toggle each table.
--
-- What this does: adds the three tables to the supabase_realtime publication
-- so Postgres streams WAL events for them to connected clients.
-- RLS policies on each table still apply — clients only receive rows they
-- are authorized to see.

alter publication supabase_realtime add table friendships;
alter publication supabase_realtime add table activities;
alter publication supabase_realtime add table car_spots;

-- Verify with:
-- select tablename from pg_publication_tables where pubname = 'supabase_realtime';
