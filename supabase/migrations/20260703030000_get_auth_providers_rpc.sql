-- Lets the email-entry screen distinguish "no account", "has an email/password
-- identity", and "Google-only, no password identity yet" without exposing
-- auth.users/auth.identities to the client. SECURITY DEFINER so it can read
-- them under the function owner's privileges; callers only get provider names
-- back (e.g. {'google'}, {'email'}, {} for no account).
create or replace function public.get_auth_providers(p_email text)
returns text[]
language sql
security definer
set search_path = public, auth
as $$
  select coalesce(array_agg(distinct i.provider), array[]::text[])
  from auth.identities i
  join auth.users u on u.id = i.user_id
  where lower(u.email) = lower(p_email);
$$;

revoke all on function public.get_auth_providers(text) from public;
grant execute on function public.get_auth_providers(text) to anon, authenticated;
