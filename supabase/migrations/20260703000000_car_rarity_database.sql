-- ============================================================
--  CAR RARITY + POINTS DATABASE — FOUNDATION
--
--  Adds the reference/catalog tables a spotted car maps to
--  (rarity_tiers, car_definitions), plus the additive columns on
--  car_spots needed to record what the AI actually saw vs. what the
--  user confirmed, which catalog entry (if any) it matched, and how
--  many points it was awarded.
--
--  This is a FOUNDATION migration: the seed data below is a small,
--  hand-picked starter set (~30 cars), not a real catalog. See the
--  TODOs near the seed data for how this is meant to grow.
-- ============================================================

-- ---------- RARITY TIERS ----------
-- Single source of truth for tier -> base point value. Application code
-- should read base_points from here rather than hardcoding it — see
-- `RarityTier`/`RarityTierInfo` in the Swift app.
create table rarity_tiers (
  tier        text primary key,
  base_points integer not null check (base_points > 0),
  sort_order  integer not null,
  created_at  timestamptz not null default now()
);

insert into rarity_tiers (tier, base_points, sort_order) values
  ('daily',     10,   1),
  ('uncommon',  25,   2),
  ('rare',      75,   3),
  ('iconic',    200,  4),
  ('legendary', 500,  5),
  ('unicorn',   1500, 6);

alter table rarity_tiers enable row level security;
create policy "rarity_tiers: read for authenticated"
  on rarity_tiers for select to authenticated using (true);

-- ---------- CAR DEFINITIONS ----------
-- The catalog a spotted car is matched against. year_start/year_end are
-- intentionally broad (see findBestCarDefinitionMatch in the app) since
-- the AI only ever returns a rough year estimate, never an exact year.
create table car_definitions (
  id                 uuid primary key default gen_random_uuid(),
  make               text not null,
  model              text not null,
  trim               text,
  generation_name    text,
  year_start         integer not null,
  year_end           integer not null,
  body_style         text,
  rarity_tier        text not null references rarity_tiers(tier),
  tags               text[] not null default '{}',
  region             text not null default 'US',
  is_active          boolean not null default true,
  -- Reserved for the future 3D-model system — not used yet.
  asset_key          text,
  fallback_asset_key text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  constraint car_definitions_year_range_check check (year_end >= year_start),
  constraint car_definitions_tags_check check (
    tags <@ array[
      'jdm','muscle','exotic','classic','luxury','ev','truck','offroader',
      'supercar','hypercar','sleeper','daily_driver','enthusiast','german',
      'american','japanese','korean','british','italian','performance',
      'suv','sedan','coupe','hatchback','wagon','van','pickup'
    ]::text[]
  )
);

create index idx_car_definitions_make_model on car_definitions (make, model);
create index idx_car_definitions_rarity     on car_definitions (rarity_tier);
create index idx_car_definitions_active     on car_definitions (is_active);

create function car_definitions_set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger car_definitions_touch_updated_at
  before update on car_definitions
  for each row execute function car_definitions_set_updated_at();

alter table car_definitions enable row level security;
create policy "car_definitions: read for authenticated"
  on car_definitions for select to authenticated using (true);

-- Convenience read surface joining in the tier's base_points, so callers
-- that just want "how many points is this car worth" don't need to join
-- rarity_tiers themselves. base_points is NOT duplicated onto
-- car_definitions itself — rarity_tiers stays the single source of truth.
create view car_definitions_with_points as
  select cd.*, rt.base_points
  from car_definitions cd
  join rarity_tiers rt on rt.tier = cd.rarity_tier;

-- ---------- CAR_SPOTS: AI vs. confirmed identity + catalog match + points ----------
-- Additive only. `make`/`model`/`year`/`color`/`trim` (added in prior
-- migrations) already hold the user-confirmed/final values that get
-- posted — they are this table's "user_confirmed_*" fields, so they are
-- NOT duplicated here. What's new is the raw AI guess (kept for audit and
-- so a future catalog expansion can re-match old spots), which catalog
-- entry this spot matched, and the actual point breakdown.
alter table car_spots add column if not exists car_definition_id uuid references car_definitions(id) on delete set null;
alter table car_spots add column if not exists ai_make text;
alter table car_spots add column if not exists ai_model text;
alter table car_spots add column if not exists ai_estimated_year_start integer;
alter table car_spots add column if not exists ai_estimated_year_end integer;
alter table car_spots add column if not exists ai_body_style text;
alter table car_spots add column if not exists ai_image_quality_score double precision;
alter table car_spots add column if not exists base_points_awarded integer;
alter table car_spots add column if not exists bonus_points_awarded integer;
alter table car_spots add column if not exists awarded_points integer;

create index idx_car_spots_car_definition on car_spots (car_definition_id);

-- ============================================================
--  STARTER SEED DATA — ~38 rows (33 real cars + 5 generic body-style
--  fallback anchors), hand-picked, NOT exhaustive.
--
--  TODO: this needs to be replaced/expanded with a real, validated
--  dataset (thousands of rows) imported from CSV or an external car
--  database. Year ranges here are rough approximations for common-sense
--  matching, not verified against real generation boundaries. Rarity
--  tier assignments are a starting judgment call, not a rigorous
--  real-world-scarcity study — expect to revisit both as more spot data
--  comes in.
-- ============================================================

insert into car_definitions (make, model, year_start, year_end, body_style, rarity_tier, tags) values
  -- daily: high-volume, everyday U.S. mass-market cars
  ('Toyota',     'Camry',     1997, 2026, 'sedan', 'daily', array['sedan','daily_driver','japanese']),
  ('Honda',      'Accord',    1998, 2026, 'sedan', 'daily', array['sedan','daily_driver','japanese']),
  ('Toyota',     'Corolla',   1998, 2026, 'sedan', 'daily', array['sedan','daily_driver','japanese']),
  ('Honda',      'Civic',     1996, 2026, 'sedan', 'daily', array['sedan','daily_driver','japanese']),
  ('Subaru',     'Outback',   2000, 2026, 'wagon', 'daily', array['wagon','daily_driver','japanese']),
  ('Toyota',     'RAV4',      2000, 2026, 'suv',   'daily', array['suv','daily_driver','japanese']),
  ('Honda',      'CR-V',      1997, 2026, 'suv',   'daily', array['suv','daily_driver','japanese']),
  ('Ford',       'F-150',     1997, 2026, 'pickup','daily', array['pickup','truck','daily_driver','american']),
  ('Tesla',      'Model 3',   2017, 2026, 'sedan', 'daily', array['sedan','daily_driver','ev']),
  ('Chevrolet',  'Silverado', 1999, 2026, 'pickup','daily', array['pickup','truck','daily_driver','american']),
  ('Nissan',     'Altima',    1998, 2026, 'sedan', 'daily', array['sedan','daily_driver','japanese']),
  ('Hyundai',    'Elantra',   2000, 2026, 'sedan', 'daily', array['sedan','daily_driver','korean']),

  -- uncommon: enthusiast/near-luxury, seen less often than the above
  ('Subaru',      'WRX',        2002, 2026, 'sedan', 'uncommon', array['sedan','japanese','jdm','enthusiast','performance']),
  ('Mazda',       'MX-5 Miata', 1990, 2026, 'coupe', 'uncommon', array['coupe','japanese','jdm','enthusiast']),
  ('Toyota',      'Supra',      2019, 2026, 'coupe', 'uncommon', array['coupe','japanese','jdm','performance','enthusiast']),
  ('BMW',         '3 Series',   1990, 2026, 'sedan', 'uncommon', array['sedan','german','luxury','enthusiast']),
  ('Mercedes-Benz','C-Class',   1994, 2026, 'sedan', 'uncommon', array['sedan','german','luxury']),
  ('Audi',        'A4',         1995, 2026, 'sedan', 'uncommon', array['sedan','german','luxury']),
  ('Dodge',       'Charger',    2006, 2026, 'sedan', 'uncommon', array['sedan','american','muscle','performance']),
  ('Dodge',       'Challenger', 2008, 2026, 'coupe', 'uncommon', array['coupe','american','muscle','performance']),
  ('Ford',        'Mustang',    1990, 2026, 'coupe', 'uncommon', array['coupe','american','muscle','performance','enthusiast']),
  ('Jeep',        'Wrangler',   1997, 2026, 'suv',   'uncommon', array['suv','american','offroader']),

  -- rare: enthusiast performance cars, uncommon on the road
  ('Honda',      'Civic Type R', 2017, 2026, 'hatchback', 'rare', array['hatchback','japanese','jdm','performance','enthusiast']),
  ('BMW',        'M3',           1990, 2026, 'coupe',     'rare', array['coupe','german','performance','enthusiast']),
  ('Porsche',    '911',          1990, 2026, 'coupe',     'rare', array['coupe','german','performance','enthusiast']),
  ('Chevrolet',  'Corvette',     1990, 2026, 'coupe',     'rare', array['coupe','american','performance','enthusiast']),

  -- iconic: halo/limited-volume performance cars
  ('Nissan', 'GT-R', 2009, 2026, 'coupe', 'iconic', array['coupe','japanese','jdm','supercar','performance']),
  ('Acura',  'NSX',  1991, 2026, 'coupe', 'iconic', array['coupe','japanese','jdm','supercar','performance']),

  -- legendary: exotic supercars
  ('Lamborghini', 'Huracan', 2014, 2026, 'coupe', 'legendary', array['coupe','italian','supercar','exotic','performance']),
  ('Ferrari',     '458',     2009, 2015, 'coupe', 'legendary', array['coupe','italian','supercar','exotic','performance']),

  -- unicorn: extremely limited-production, near-mythical spots
  ('Ferrari', 'F40',        1987, 1992, 'coupe', 'unicorn', array['coupe','italian','supercar','exotic','classic','performance']),
  ('Porsche', 'Carrera GT', 2004, 2007, 'coupe', 'unicorn', array['coupe','german','supercar','exotic','performance']),
  ('Bugatti', 'Chiron',     2016, 2026, 'coupe', 'unicorn', array['coupe','hypercar','exotic','performance']),

  -- Generic body-style fallback anchors — NOT real cars. These exist only
  -- for the last-resort "we couldn't match make/model to anything in the
  -- catalog, but the AI gave us a body style" case (see
  -- CarDefinitionService.bestMatch). Deliberately always 'daily' tier: with
  -- no real make/model match, we have no basis to award anything above the
  -- lowest tier — avoids over-rewarding uncertain recognition.
  ('Generic', 'Sedan',     1990, 2026, 'sedan',     'daily', array['sedan','daily_driver']),
  ('Generic', 'SUV',       1990, 2026, 'suv',       'daily', array['suv','daily_driver']),
  ('Generic', 'Pickup',    1990, 2026, 'pickup',    'daily', array['pickup','truck','daily_driver']),
  ('Generic', 'Coupe',     1990, 2026, 'coupe',     'daily', array['coupe','daily_driver']),
  ('Generic', 'Hatchback', 1990, 2026, 'hatchback', 'daily', array['hatchback','daily_driver']);
