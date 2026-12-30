-- Fix the like, comment, save, follower and question counters.
--
-- Problem: these seven trigger functions ran with the permissions of the person
-- acting. Row level security only lets owners update their own outfit or profile,
-- and lets nobody update a comment, so the UPDATE matched 0 rows and failed silently.
-- Cascading deletes do bypass RLS, so some counters could also drop below zero.
--
-- Fix: run them as the function owner (SECURITY DEFINER), as 002 already does for
-- view_count and save_count, never go below zero, then recount from the real rows.
--
-- search_path must include public. Updating outfit_items fires the perfect_breakdown
-- trigger from 033, which uses unqualified names and inherits this setting. With an
-- empty search_path, saving an item would fail.
--
-- Safe to run more than once. Everything is one transaction, so an error changes nothing.
-- If it stops with "lock timeout", the app was busy at that moment: run it again.

begin;

-- Pause new likes, follows and so on until commit, so the recount cannot miss one.
-- Reads keep working. comment_likes comes before comments because liking a comment
-- locks them in that order, and the opposite order can deadlock. 500ms is below the
-- 1s deadlock check, so under contention this gives up before any app request does.
set local lock_timeout = '500ms';
lock table public.comment_likes, public.comments, public.likes, public.saved_outfits,
  public.follows, public.saved_items, public.item_questions
  in share row exclusive mode;

-- Stop if another trigger already changes these counters. It may have done nothing
-- until now, but it would double count once the functions below work.
do $$
declare
  extra text;
begin
  select string_agg(format('%s on %s', t.tgname, t.tgrelid::regclass), ', ') into extra
  from pg_trigger t
  join pg_proc f on f.oid = t.tgfoid
  where not t.tgisinternal
    and t.tgrelid in (
      'public.likes'::regclass, 'public.comments'::regclass, 'public.saved_outfits'::regclass,
      'public.follows'::regclass, 'public.comment_likes'::regclass,
      'public.saved_items'::regclass, 'public.item_questions'::regclass
    )
    and f.prosrc ~ '(likes|comments|saves|followers|questions)_count'
    and t.tgname not in (
      'likes_count_trigger', 'comments_count_trigger', 'saves_count_trigger',
      'followers_count_trigger', 'comment_likes_count_trigger',
      'item_saves_count_trigger', 'item_questions_count_trigger'
    );
  if extra is not null then
    raise exception 'Nothing was changed. These extra triggers would double count: %', extra;
  end if;
end;
$$;

-- ─── Trigger functions ───────────────────────────────────────────────────────

create or replace function public.update_likes_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if TG_OP = 'INSERT' then
    update public.outfits set likes_count = likes_count + 1 where id = NEW.outfit_id;
  elsif TG_OP = 'DELETE' then
    update public.outfits set likes_count = greatest(0, likes_count - 1) where id = OLD.outfit_id;
  end if;
  return null;
end;
$$;

create or replace function public.update_comments_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if TG_OP = 'INSERT' then
    update public.outfits set comments_count = comments_count + 1 where id = NEW.outfit_id;
  elsif TG_OP = 'DELETE' then
    update public.outfits set comments_count = greatest(0, comments_count - 1) where id = OLD.outfit_id;
  end if;
  return null;
end;
$$;

create or replace function public.update_saves_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if TG_OP = 'INSERT' then
    update public.outfits set saves_count = saves_count + 1 where id = NEW.outfit_id;
  elsif TG_OP = 'DELETE' then
    update public.outfits set saves_count = greatest(0, saves_count - 1) where id = OLD.outfit_id;
  end if;
  return null;
end;
$$;

create or replace function public.update_followers_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if TG_OP = 'INSERT' then
    update public.profiles set followers_count = followers_count + 1 where id = NEW.following_id;
  elsif TG_OP = 'DELETE' then
    update public.profiles set followers_count = greatest(0, followers_count - 1) where id = OLD.following_id;
  end if;
  return null;
end;
$$;

create or replace function public.update_comment_likes_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if TG_OP = 'INSERT' then
    update public.comments set likes_count = likes_count + 1 where id = NEW.comment_id;
  elsif TG_OP = 'DELETE' then
    update public.comments set likes_count = greatest(0, likes_count - 1) where id = OLD.comment_id;
  end if;
  return null;
end;
$$;

create or replace function public.update_item_saves_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if TG_OP = 'INSERT' then
    update public.outfit_items set saves_count = saves_count + 1 where id = NEW.item_id;
  elsif TG_OP = 'DELETE' then
    update public.outfit_items set saves_count = greatest(0, saves_count - 1) where id = OLD.item_id;
  end if;
  return null;
end;
$$;

create or replace function public.update_item_questions_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if TG_OP = 'INSERT' then
    update public.outfit_items set questions_count = questions_count + 1 where id = NEW.item_id;
  elsif TG_OP = 'DELETE' then
    update public.outfit_items set questions_count = greatest(0, questions_count - 1) where id = OLD.item_id;
  end if;
  return null;
end;
$$;

-- ─── Triggers ────────────────────────────────────────────────────────────────
-- Same names and events as before.

create or replace trigger likes_count_trigger
  after insert or delete on public.likes
  for each row execute function public.update_likes_count();

create or replace trigger comments_count_trigger
  after insert or delete on public.comments
  for each row execute function public.update_comments_count();

create or replace trigger saves_count_trigger
  after insert or delete on public.saved_outfits
  for each row execute function public.update_saves_count();

create or replace trigger followers_count_trigger
  after insert or delete on public.follows
  for each row execute function public.update_followers_count();

create or replace trigger comment_likes_count_trigger
  after insert or delete on public.comment_likes
  for each row execute function public.update_comment_likes_count();

create or replace trigger item_saves_count_trigger
  after insert or delete on public.saved_items
  for each row execute function public.update_item_saves_count();

create or replace trigger item_questions_count_trigger
  after insert or delete on public.item_questions
  for each row execute function public.update_item_questions_count();

-- ─── Recount from the real rows ──────────────────────────────────────────────
-- Only rows whose stored count is wrong are touched. view_count is left alone:
-- past views were never recorded, so there is nothing to count.

update public.outfits o
set likes_count = n.likes, comments_count = n.comments, saves_count = n.saves
from (
  select
    id,
    (select count(*) from public.likes l         where l.outfit_id = outfits.id) as likes,
    (select count(*) from public.comments c      where c.outfit_id = outfits.id) as comments,
    (select count(*) from public.saved_outfits s where s.outfit_id = outfits.id) as saves
  from public.outfits
) n
where n.id = o.id
  and (o.likes_count, o.comments_count, o.saves_count) is distinct from (n.likes, n.comments, n.saves);

update public.profiles p
set followers_count = n.followers
from (
  select id, (select count(*) from public.follows f where f.following_id = profiles.id) as followers
  from public.profiles
) n
where n.id = p.id and p.followers_count is distinct from n.followers;

update public.comments c
set likes_count = n.likes
from (
  select id, (select count(*) from public.comment_likes cl where cl.comment_id = comments.id) as likes
  from public.comments
) n
where n.id = c.id and c.likes_count is distinct from n.likes;

update public.outfit_items i
set saves_count = n.saves, questions_count = n.questions
from (
  select
    id,
    (select count(*) from public.saved_items si   where si.item_id = outfit_items.id) as saves,
    (select count(*) from public.item_questions q where q.item_id = outfit_items.id) as questions
  from public.outfit_items
) n
where n.id = i.id
  and (i.saves_count, i.questions_count) is distinct from (n.saves, n.questions);

commit;
