-- Lets the signed-out email-entry screen branch between "sign in" and
-- "sign up" without exposing auth.users to the client. SECURITY DEFINER so it
-- can read auth.users under the function owner's privileges; callers only
-- ever get a boolean back.
create or replace function public.email_exists(p_email text)
returns boolean
language sql
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from auth.users where lower(email) = lower(p_email)
  );
$$;

revoke all on function public.email_exists(text) from public;
grant execute on function public.email_exists(text) to anon, authenticated;
