-- Stop users from making themselves admin.
--
-- Problem: profiles_update (001) lets people edit their own row and does not limit
-- which columns, so any signed-in user could set is_admin = true on themselves and
-- then read every report and all beta feedback.
--
-- Fix: refuse any change to is_admin made with a user's own permissions. The SQL
-- Editor and the service role key can still change it. All other profile edits work
-- as before.
--
-- Does not change who is admin today. Does not depend on 036. Safe to run more than
-- once. If it stops with "lock timeout", nothing changed: run it again.

begin;

set local lock_timeout = '500ms';

-- Must stay SECURITY INVOKER (the default). As SECURITY DEFINER, current_user would
-- always be the function owner and the check would never fire.
create or replace function public.protect_admin_flag()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  -- OLD is null on insert, so a new profile cannot start as admin either.
  if current_user in ('anon', 'authenticated')
     and coalesce(NEW.is_admin, false) is distinct from coalesce(OLD.is_admin, false) then
    raise exception 'is_admin cannot be changed by users' using errcode = '42501';
  end if;
  return NEW;
end;
$$;

create or replace trigger protect_admin_flag_trigger
  before insert or update on public.profiles
  for each row execute function public.protect_admin_flag();

commit;
