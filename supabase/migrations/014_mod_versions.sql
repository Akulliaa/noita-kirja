-- 014: which version of the tracker mod each player has downloaded.
--
-- When a player downloads the mod (Tracker page), the site records the version it hands
-- out. When a new version of the mod comes out, everyone whose recorded version is older
-- gets a notice on the site until they download it again (nothing to do in the game:
-- a new download also replaces the key, so the previous mod stops working anyway).
--
-- create_tracker_key() gets a sibling create_tracker_key(p_version) used by the site;
-- the old one keeps working (version unknown) for a site still open from before.
-- Run after 013. Safe to run again.

create table if not exists public.tracker_mods (
  player_id      uuid primary key references public.profiles (id) on delete cascade,
  version        text,                               -- null = unknown (downloaded before 014)
  downloaded_at  timestamptz not null default now()
);
alter table public.tracker_mods enable row level security;
drop policy if exists "tracker_mods: members read" on public.tracker_mods;
create policy "tracker_mods: members read" on public.tracker_mods
  for select to authenticated using (public.is_member());
revoke all on public.tracker_mods from anon;
revoke insert, update, delete on public.tracker_mods from authenticated; -- only create_tracker_key() writes

do $$ begin
  alter publication supabase_realtime add table public.tracker_mods;
exception when duplicate_object then null; end $$;

-- Players who already have a key. '8575876a' is the version put online on 10 Dec 2026
-- around 12:24 UTC: keys created after that came with it. Older keys = older version.
-- (If the mod changed again since, the site sees a different version and shows them
-- as outdated, which is then right too.)
insert into public.tracker_mods (player_id, version, downloaded_at)
select k.player_id,
       case when k.created_at >= timestamptz '2026-12-10 12:35:00+00' then '8575876a' end,
       k.created_at
  from public.tracker_keys k
on conflict (player_id) do nothing;

-- Create (or replace) the caller's tracker key and note the mod version downloaded with it.
create or replace function public.create_tracker_key(p_version text) returns text
language plpgsql security definer set search_path = '' as $$
declare
  k text;
  v text := nullif(left(trim(coalesce(p_version, '')), 40), '');
begin
  if not public.is_member() then raise exception 'forbidden'; end if;
  k := encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.tracker_keys (player_id, key_hash)
  values ((select auth.uid()), encode(extensions.digest(k, 'sha256'), 'hex'))
  on conflict (player_id) do update set key_hash = excluded.key_hash, created_at = now();
  insert into public.tracker_mods (player_id, version, downloaded_at)
  values ((select auth.uid()), v, now())
  on conflict (player_id) do update set version = excluded.version, downloaded_at = now();
  return k;
end $$;

-- The call without version (site from before 014): same thing, version unknown.
create or replace function public.create_tracker_key() returns text
language sql security definer set search_path = '' as $$
  select public.create_tracker_key(null::text);
$$;

revoke execute on function public.create_tracker_key(text) from public, anon;
revoke execute on function public.create_tracker_key() from public, anon;
grant execute on function public.create_tracker_key(text) to authenticated;
grant execute on function public.create_tracker_key() to authenticated;

notify pgrst, 'reload schema';
