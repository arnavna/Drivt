-- ============================================================
--  GARAGE + CAR SPOTTING — ADDITIVE MIGRATION
--  Run this in the Supabase SQL Editor AFTER schema.sql.
--  Everything here is additive (new nullable columns / new table).
--  Nothing in schema.sql is modified, dropped, or renamed.
-- ============================================================

-- ---------- cars: personal notes on a garage/dream car ----------
-- Nullable, so existing rows and existing app code are unaffected.
alter table cars
  add column if not exists notes text;

-- ---------- car_spots: vague, human-readable location ----------
-- We intentionally do NOT store exact street-level location. The app
-- rounds/coarsens latitude/longitude client-side before insert (see
-- LocationService), and stores a reverse-geocoded "City, ST" string here
-- so the UI/feed never has to re-geocode or expose precise coordinates.
alter table car_spots
  add column if not exists location_label text;

-- ---------- notifications ----------
-- Mirrors the "activities" table's normalized-pointer style: no stored
-- title/body text, just the pieces needed to build copy at read time
-- (join actor + car_spot). Currently only fired for car_spotted.
create type notification_type as enum ('car_spotted');

create table if not exists notifications (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references profiles(id) on delete cascade,
  actor_id     uuid references profiles(id) on delete set null,
  type         notification_type not null default 'car_spotted',
  car_spot_id  uuid references car_spots(id) on delete cascade,
  is_read      boolean not null default false,
  created_at   timestamptz not null default now()
);

create index if not exists idx_notifications_user_created
  on notifications (user_id, created_at desc);

alter table notifications enable row level security;

-- You can only read/mark-read your own notifications.
create policy "notifications: read own"
  on notifications for select to authenticated
  using (auth.uid() = user_id);

create policy "notifications: update own"
  on notifications for update to authenticated
  using (auth.uid() = user_id);

-- Anyone signed in can create a notification row for someone else, but
-- only as themselves (actor_id must be the caller) — prevents spoofing
-- notifications "from" other users while keeping recipient targeting simple.
create policy "notifications: insert as self"
  on notifications for insert to authenticated
  with check (auth.uid() = actor_id);
