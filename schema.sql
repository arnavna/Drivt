-- ============================================================
--  CAR SOCIAL APP — STARTER SCHEMA (Supabase / Postgres)
--  Paste this into the Supabase SQL Editor and run it once.
--  Covers all three people's features (shared schema).
--  Adjust column names WITH your teammates before they build.
-- ============================================================

-- ---------- ENUMS ----------
create type car_type          as enum ('owned', 'dream');
create type friendship_status as enum ('pending', 'accepted', 'declined', 'blocked');
create type activity_type     as enum ('car_spotted', 'car_added', 'drive_logged');
create type challenge_type    as enum ('car_spotting');

-- ---------- PROFILES ----------
-- One row per user. Mirrors auth.users (created automatically by trigger below).
create table profiles (
  id                   uuid primary key references auth.users(id) on delete cascade,
  username             text unique,
  display_name         text,
  avatar_url           text,
  daily_driver_car_id  uuid,               -- FK added after `cars` exists
  created_at           timestamptz not null default now()  -- "when you joined"
);

-- ---------- CARS (garage + dream cars in one table) ----------
create table cars (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null references profiles(id) on delete cascade,
  car_type    car_type not null default 'owned',   -- 'owned' = garage, 'dream' = dream car
  make        text not null,
  model       text not null,
  year        int,
  color       text,
  nickname    text,
  image_url   text,
  created_at  timestamptz not null default now()
);

-- Now that cars exists, wire up the daily-driver FK on profiles.
alter table profiles
  add constraint fk_daily_driver
  foreign key (daily_driver_car_id) references cars(id) on delete set null;

-- ---------- CHALLENGES (the weekly challenge / current game) ----------
create table challenges (
  id          uuid primary key default gen_random_uuid(),
  type        challenge_type not null default 'car_spotting',
  title       text not null,
  starts_at   timestamptz not null,
  ends_at     timestamptz not null,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

-- ---------- CAR SPOTS (a spot event; leaderboard is COUNT of these) ----------
create table car_spots (
  id            uuid primary key default gen_random_uuid(),
  spotter_id    uuid not null references profiles(id) on delete cascade,
  challenge_id  uuid references challenges(id) on delete set null,
  make          text,
  model         text,
  year          int,
  image_url     text,
  latitude      double precision,
  longitude     double precision,
  note          text,
  spotted_at    timestamptz not null default now()
);

-- ---------- DRIVES (shows up in the activity feed) ----------
create table drives (
  id             uuid primary key default gen_random_uuid(),
  driver_id      uuid not null references profiles(id) on delete cascade,
  car_id         uuid references cars(id) on delete set null,
  started_at     timestamptz not null default now(),
  ended_at       timestamptz,
  distance_miles double precision,
  note           text
);

-- ---------- FRIENDSHIPS (handles requests AND accepted friends) ----------
create table friendships (
  id            uuid primary key default gen_random_uuid(),
  requester_id  uuid not null references profiles(id) on delete cascade,
  addressee_id  uuid not null references profiles(id) on delete cascade,
  status        friendship_status not null default 'pending',
  created_at    timestamptz not null default now(),
  unique (requester_id, addressee_id),
  check (requester_id <> addressee_id)
);

-- ---------- GROUPS (a named subset of your friends) ----------
create table groups (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  owner_id    uuid not null references profiles(id) on delete cascade,
  created_at  timestamptz not null default now()
);

create table group_members (
  group_id    uuid not null references groups(id) on delete cascade,
  user_id     uuid not null references profiles(id) on delete cascade,
  joined_at   timestamptz not null default now(),
  primary key (group_id, user_id)
);

-- ---------- ACTIVITIES (the unified home / friend feed) ----------
-- One row per feed-worthy event. Exactly one of the *_id columns is set,
-- matching `type`. Person 3 reads this to build the feed.
create table activities (
  id           uuid primary key default gen_random_uuid(),
  actor_id     uuid not null references profiles(id) on delete cascade,
  type         activity_type not null,
  car_id       uuid references cars(id)      on delete cascade,
  car_spot_id  uuid references car_spots(id) on delete cascade,
  drive_id     uuid references drives(id)    on delete cascade,
  created_at   timestamptz not null default now()
);

-- Helpful indexes for the feed + leaderboard.
create index idx_activities_actor_created on activities (actor_id, created_at desc);
create index idx_car_spots_challenge      on car_spots (challenge_id, spotter_id);
create index idx_cars_owner               on cars (owner_id);

-- ============================================================
--  AUTO-CREATE A PROFILE ROW WHEN A USER SIGNS UP
--  This is standard Supabase practice. Runs on the auth schema.
-- ============================================================
create function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, new.raw_user_meta_data->>'full_name');
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============================================================
--  ROW LEVEL SECURITY (RLS)
--  IMPORTANT: Enabling RLS with NO policy = nobody can read/write.
--  You must add a policy for every table + every action you allow.
--  Pattern used here: any signed-in user can READ; only the owner WRITES.
--  Tighten to friends-only later; open reads are fine for an MVP.
-- ============================================================

-- profiles
alter table profiles enable row level security;
create policy "profiles: read for authenticated"
  on profiles for select to authenticated using (true);
create policy "profiles: update own"
  on profiles for update to authenticated using (auth.uid() = id);

-- cars
alter table cars enable row level security;
create policy "cars: read for authenticated"
  on cars for select to authenticated using (true);
create policy "cars: insert own"
  on cars for insert to authenticated with check (auth.uid() = owner_id);
create policy "cars: update own"
  on cars for update to authenticated using (auth.uid() = owner_id);
create policy "cars: delete own"
  on cars for delete to authenticated using (auth.uid() = owner_id);

-- car_spots
alter table car_spots enable row level security;
create policy "spots: read for authenticated"
  on car_spots for select to authenticated using (true);
create policy "spots: insert own"
  on car_spots for insert to authenticated with check (auth.uid() = spotter_id);
create policy "spots: update own"
  on car_spots for update to authenticated using (auth.uid() = spotter_id);
create policy "spots: delete own"
  on car_spots for delete to authenticated using (auth.uid() = spotter_id);

-- drives
alter table drives enable row level security;
create policy "drives: read for authenticated"
  on drives for select to authenticated using (true);
create policy "drives: write own"
  on drives for all to authenticated
  using (auth.uid() = driver_id) with check (auth.uid() = driver_id);

-- friendships (you can see/act on rows you're part of)
alter table friendships enable row level security;
create policy "friendships: read own"
  on friendships for select to authenticated
  using (auth.uid() = requester_id or auth.uid() = addressee_id);
create policy "friendships: insert as requester"
  on friendships for insert to authenticated
  with check (auth.uid() = requester_id);
create policy "friendships: update if involved"
  on friendships for update to authenticated
  using (auth.uid() = requester_id or auth.uid() = addressee_id);

-- challenges (read-only for users; you seed them yourself as admin)
alter table challenges enable row level security;
create policy "challenges: read for authenticated"
  on challenges for select to authenticated using (true);

-- groups + members
alter table groups enable row level security;
create policy "groups: read for authenticated"
  on groups for select to authenticated using (true);
create policy "groups: write own"
  on groups for all to authenticated
  using (auth.uid() = owner_id) with check (auth.uid() = owner_id);

alter table group_members enable row level security;
create policy "group_members: read for authenticated"
  on group_members for select to authenticated using (true);
create policy "group_members: insert self"
  on group_members for insert to authenticated with check (auth.uid() = user_id);

-- activities
alter table activities enable row level security;
create policy "activities: read for authenticated"
  on activities for select to authenticated using (true);
create policy "activities: insert own"
  on activities for insert to authenticated with check (auth.uid() = actor_id);

-- ============================================================
--  STORAGE POLICIES
--  Create these buckets in the dashboard first (Storage > New bucket):
--    avatars      (public read)
--    car-images   (public read)
--    spot-images  (public read)
--  Convention: store files at  <user_id>/<filename>  so the policy
--  below lets a user write ONLY inside their own folder.
-- ============================================================
create policy "storage: users write own folder"
  on storage.objects for insert to authenticated
  with check (
    bucket_id in ('avatars','car-images','spot-images')
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "storage: users update own folder"
  on storage.objects for update to authenticated
  using (
    bucket_id in ('avatars','car-images','spot-images')
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "storage: public read"
  on storage.objects for select to public
  using (bucket_id in ('avatars','car-images','spot-images'));