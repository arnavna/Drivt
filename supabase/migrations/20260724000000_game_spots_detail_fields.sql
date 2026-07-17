-- ============================================================
--  GAME QUALIFYING SPOTS — ADD CAPTION + INTRO YEAR + TOP SPEED
--
--  ActiveGameView's "recent qualifying spots" rows already open a detail
--  sheet built from ActivityCarSpotCard (isDetailView: true) — the same
--  component Garage/Home use, which shows the spotter's caption plus a
--  Rarity/Introduced/Top Speed line via SpotStatsView. But this view never
--  selected cs.note or cd.production_start_year/cd.top_speed_mph, so that
--  sheet always rendered with those fields blank. Appends them as trailing
--  columns only (CREATE OR REPLACE VIEW), same pattern as
--  20260722000000_qualifying_spots_rarity.sql — everything before stays
--  untouched.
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
    cd.rarity_tier,
    cs.note,
    cd.production_start_year,
    cd.top_speed_mph
  from game_spot_entries gse
  join car_spots cs on cs.id = gse.spot_id
  join profiles p on p.id = gse.user_id
  left join car_definitions cd on cd.id = gse.car_definition_id;
