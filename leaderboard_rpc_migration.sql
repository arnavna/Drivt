-- leaderboard_rpc_migration.sql
-- Run once in the Supabase SQL Editor.
-- Creates a read-only RPC the app calls to fetch the ranked leaderboard for
-- a given challenge. DENSE_RANK is used so tied users share the same rank
-- (e.g. two users with 5 spots are both rank 2; next rank is 3, not 4).

create or replace function get_challenge_leaderboard(p_challenge_id uuid)
returns table (
    user_id      uuid,
    display_name text,
    spot_count   bigint,
    rank         bigint
)
language sql
security definer
stable
as $$
    select
        s.spotter_id                                                  as user_id,
        coalesce(p.display_name, p.username, 'Unknown')               as display_name,
        count(*)                                                       as spot_count,
        dense_rank() over (order by count(*) desc)                    as rank
    from   car_spots s
    join   profiles  p on p.id = s.spotter_id
    where  s.challenge_id = p_challenge_id
    group  by s.spotter_id, p.display_name, p.username
    order  by rank, display_name;
$$;

-- Grant execute to authenticated users (RLS on the underlying tables still applies).
grant execute on function get_challenge_leaderboard(uuid) to authenticated;
