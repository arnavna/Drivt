-- ============================================================
--  GAMES — FOUNDATION FOR "SPOT RACE" (AND FUTURE GAME TYPES)
--
--  Additive only — does not modify car_spots, car_definitions, or
--  rarity_tiers, only reads from them. `game_type` is a free column (not
--  a hardcoded single-value enum) so future game types can be added
--  later without another migration touching this table's shape.
--
--  `groups`/`group_members`/`group_invites` already exist (see
--  Assets/sql/group_migration.sql, applied separately, earlier) — this
--  migration only reads them (groups.owner_id, not creator_id) and does
--  not recreate or re-policy them.
--
--  Layout: all tables/indexes/triggers are created first (in FK-dependency
--  order), then all RLS policies (several policies cross-reference other
--  tables in this migration, so those tables must already exist), then
--  read-helper views.
-- ============================================================

-- ---------- TABLES ----------

create table games (
  id                 uuid primary key default gen_random_uuid(),
  creator_id         uuid not null references profiles(id) on delete cascade,
  group_id           uuid references groups(id) on delete set null,
  title              text not null,
  -- Free text, not a single-value check, so new game types don't need a
  -- migration to this table — v1 only ever writes 'spot_race'.
  game_type          text not null default 'spot_race',
  -- 'first_to_points'/'first_to_rarity' were dropped before this ever
  -- shipped — only these two win conditions are selectable in v1.
  win_condition      text not null check (win_condition in (
    'most_points_by_end_time', 'first_to_specific_car'
  )),
  status             text not null default 'active' check (status in ('active', 'completed', 'cancelled')),
  -- Only value for now — column exists so a real "public games" mode can
  -- be added later without a schema change.
  visibility         text not null default 'private' check (visibility in ('private')),
  starts_at          timestamptz not null default now(),
  ends_at            timestamptz,
  target_points      integer,
  target_rarity_tier text references rarity_tiers(tier),
  target_car_make    text,
  target_car_model   text,
  winner_user_id     uuid references profiles(id) on delete set null,
  completed_at       timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),

  -- Each win condition requires its own configuration to be present —
  -- enforced here so a malformed game can't be created at all.
  constraint games_most_points_requires_end_time check (
    win_condition <> 'most_points_by_end_time' or ends_at is not null
  ),
  constraint games_first_to_car_requires_target check (
    win_condition <> 'first_to_specific_car' or (target_car_make is not null and target_car_model is not null)
  )
);

create index idx_games_status  on games (status);
create index idx_games_creator on games (creator_id);
create index idx_games_group   on games (group_id);

create function games_set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger games_touch_updated_at
  before update on games
  for each row execute function games_set_updated_at();

create table game_participants (
  id          uuid primary key default gen_random_uuid(),
  game_id     uuid not null references games(id) on delete cascade,
  user_id     uuid not null references profiles(id) on delete cascade,
  status      text not null default 'invited' check (status in ('invited', 'accepted', 'declined', 'joined')),
  joined_at   timestamptz,
  invited_by  uuid references profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (game_id, user_id)
);

create index idx_game_participants_game on game_participants (game_id);
create index idx_game_participants_user on game_participants (user_id);

create trigger game_participants_touch_updated_at
  before update on game_participants
  for each row execute function games_set_updated_at();

-- Append-only record of which spots counted toward which games — a
-- single spot can have one row per game it qualified for (see
-- GameProgressService.recordSpotAgainstActiveGames).
create table game_spot_entries (
  id                          uuid primary key default gen_random_uuid(),
  game_id                     uuid not null references games(id) on delete cascade,
  spot_id                     uuid not null references car_spots(id) on delete cascade,
  user_id                     uuid not null references profiles(id) on delete cascade,
  points_counted              integer not null default 0,
  qualifies_for_win_condition boolean not null default false,
  created_at                  timestamptz not null default now(),
  unique (game_id, spot_id)
);

create index idx_game_spot_entries_game on game_spot_entries (game_id);
create index idx_game_spot_entries_user on game_spot_entries (user_id);

-- ---------- ROW LEVEL SECURITY ----------
-- (All tables above already exist by this point — several of these
-- policies cross-reference each other. groups/group_members already have
-- their own RLS + policies from Assets/sql/group_migration.sql — not
-- touched here.)

alter table games enable row level security;
alter table game_participants enable row level security;
alter table game_spot_entries enable row level security;

-- SECURITY DEFINER helpers (same pattern as is_group_member in
-- group_migration.sql) avoid recursive RLS: games and game_participants
-- policies each reference the other table, so without bypassing RLS
-- inside these lookups, evaluating one policy re-triggers the other
-- indefinitely ("infinite recursion detected in policy").
create function is_game_creator(p_game_id uuid, p_user_id uuid)
returns boolean language sql security definer stable as $$
  select exists (
    select 1 from games where id = p_game_id and creator_id = p_user_id
  );
$$;

create function is_game_participant(p_game_id uuid, p_user_id uuid)
returns boolean language sql security definer stable as $$
  select exists (
    select 1 from game_participants where game_id = p_game_id and user_id = p_user_id
  );
$$;

create function is_joined_game_participant(p_game_id uuid, p_user_id uuid)
returns boolean language sql security definer stable as $$
  select exists (
    select 1 from game_participants
    where game_id = p_game_id and user_id = p_user_id and status = 'joined'
  );
$$;

-- Private games: visible only to the creator and invited/joined participants.
create policy "games: select creator or participant"
  on games for select to authenticated using (
    creator_id = auth.uid() or is_game_participant(id, auth.uid())
  );

create policy "games: creator inserts"
  on games for insert to authenticated with check (creator_id = auth.uid());

-- Completion is triggered by whichever participant's spot wins, not just
-- the creator, so any participant can update (the app only ever sends
-- status/winner_user_id/completed_at in that path — see GameProgressService).
create policy "games: creator or participant updates"
  on games for update to authenticated using (
    creator_id = auth.uid() or is_game_participant(id, auth.uid())
  );

create policy "game_participants: select own or shared game"
  on game_participants for select to authenticated using (
    user_id = auth.uid()
    or is_game_creator(game_id, auth.uid())
    or is_game_participant(game_id, auth.uid())
  );

-- Bulk-invited at creation time, from the creator's own client.
create policy "game_participants: creator inserts invites"
  on game_participants for insert to authenticated with check (
    is_game_creator(game_id, auth.uid())
  );

-- A participant accepts/joins/declines their own row; the creator can
-- also manage rows on games they created.
create policy "game_participants: self or creator updates"
  on game_participants for update to authenticated using (
    user_id = auth.uid() or is_game_creator(game_id, auth.uid())
  );

create policy "game_spot_entries: select own or shared game"
  on game_spot_entries for select to authenticated using (
    user_id = auth.uid()
    or is_game_creator(game_id, auth.uid())
    or is_game_participant(game_id, auth.uid())
  );

-- Only a joined participant can record their own entries.
create policy "game_spot_entries: joined participant inserts own"
  on game_spot_entries for insert to authenticated with check (
    user_id = auth.uid() and is_joined_game_participant(game_id, auth.uid())
  );

-- ---------- READ HELPERS ----------

-- Every participant, with their aggregate points and qualifying-spot
-- count for that game — 0/none if they haven't spotted anything yet
-- (LEFT JOIN, not driven off game_spot_entries, so non-scorers still show).
create view game_leaderboard as
  select
    gp.game_id,
    gp.user_id,
    p.display_name,
    p.username,
    gp.status as participant_status,
    gp.joined_at,
    coalesce(sum(gse.points_counted), 0)::integer as total_points,
    count(gse.id) as qualifying_spot_count,
    max(gse.created_at) as last_qualifying_spot_at
  from game_participants gp
  join profiles p on p.id = gp.user_id
  left join game_spot_entries gse
    on gse.game_id = gp.game_id and gse.user_id = gp.user_id
  group by gp.game_id, gp.user_id, p.display_name, p.username, gp.status, gp.joined_at;

-- Qualifying spots with enough spot/profile detail to render a feed —
-- also doubles as "top spots" once sorted by points_counted client-side.
create view game_qualifying_spots as
  select
    gse.id as entry_id,
    gse.game_id,
    gse.spot_id,
    gse.user_id,
    gse.points_counted,
    gse.qualifies_for_win_condition,
    gse.created_at,
    cs.make,
    cs.model,
    cs.year,
    cs.image_url,
    cs.location_label,
    p.display_name,
    p.username
  from game_spot_entries gse
  join car_spots cs on cs.id = gse.spot_id
  join profiles p on p.id = gse.user_id;
