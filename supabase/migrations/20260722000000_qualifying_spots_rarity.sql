-- ============================================================
--  GAME QUALIFYING SPOTS — ADD RARITY TIER
--
--  Recent qualifying spots (ActiveGameView) showed no rarity at all —
--  the view never joined car_definitions. Appends rarity_tier only
--  (not top_speed_mph/production_start_year — not needed here, see
--  SpotStatsView for the fuller "Rarity / Introduced / Top Speed"
--  treatment used elsewhere, which this deliberately doesn't use).
--
--  LEFT JOIN, not JOIN: game_spot_entries.car_definition_id is
--  nullable (a verified spot with no catalog match still earns a flat
--  point and has nothing to rate) — an inner join would silently drop
--  those rows from the view entirely, not just omit their rarity.
--  CREATE OR REPLACE VIEW only allows appending new trailing columns,
--  never reordering/dropping existing ones — rarity_tier is added at
--  the end, everything before it is untouched.
-- ============================================================

create or replace view game_qualifying_spots as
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
    p.username,
    cd.rarity_tier
  from game_spot_entries gse
  join car_spots cs on cs.id = gse.spot_id
  join profiles p on p.id = gse.user_id
  left join car_definitions cd on cd.id = gse.car_definition_id;
