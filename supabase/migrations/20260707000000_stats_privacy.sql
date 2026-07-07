-- Per-user "stats privacy" preference: when true, other users can see a
-- profile's basic info but not its Spotted/Cars/Friends counts or detail
-- screens (garage, spotted cars, friends list). Mirrors the
-- location_sharing_enabled column — plain owner-writable boolean; profiles
-- already has a permissive "read for authenticated" / "update own" policy,
-- so no change is needed there.
alter table profiles
  add column if not exists stats_private boolean not null default false;

-- Lets any authenticated viewer read an accepted friendship row when either
-- side of it has public stats — needed so a public profile's friends list
-- (the "Friends" stat on ProfilePreviewView, when public) can be read by
-- someone who isn't themselves a party to that friendship. The existing
-- "friendships: read own" policy (requester/addressee only) is untouched;
-- this is additive.
create policy "friendships: read if either party has public stats"
  on friendships for select to authenticated
  using (
    status = 'accepted'
    and (
      exists (select 1 from profiles p where p.id = friendships.requester_id and p.stats_private = false)
      or exists (select 1 from profiles p where p.id = friendships.addressee_id and p.stats_private = false)
    )
  );
