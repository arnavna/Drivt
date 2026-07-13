-- Adds p.avatar_url to game_leaderboard so leaderboard rows can render a
-- real avatar instead of always falling back to initials. Appended at the
-- end of the select list (not next to display_name/username) so this stays
-- a valid `create or replace view` — Postgres only allows replacing a view
-- if existing output columns keep their name, position, and type.
create or replace view game_leaderboard as
  select
    gp.game_id,
    gp.user_id,
    p.display_name,
    p.username,
    gp.status as participant_status,
    gp.joined_at,
    coalesce(sum(gse.points_counted), 0)::integer as total_points,
    count(gse.id) as qualifying_spot_count,
    max(gse.created_at) as last_qualifying_spot_at,
    p.avatar_url
  from game_participants gp
  join profiles p on p.id = gp.user_id
  left join game_spot_entries gse
    on gse.game_id = gp.game_id and gse.user_id = gp.user_id
  group by gp.game_id, gp.user_id, p.display_name, p.username, gp.status, gp.joined_at, p.avatar_url;
