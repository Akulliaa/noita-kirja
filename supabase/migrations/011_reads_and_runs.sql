-- 011: books read by each player + map of the current run.
--
-- Books read (table book_reads):
--   - automatically, by the tracker, as soon as the area it reveals covers the book's spot;
--   - by hand (button on the book page), once the book's spot is explored on your map
--     (books without a map position can't be marked by hand);
--   - the player who found a book has read it.
--   This file also marks the books whose spot is already explored on someone's map
--   (painted areas count too, like 010) and the books each player found.
--
-- Current run (tables player_sessions + session_fog): what the tracker revealed since the
-- player's current run started. The updated mod sends a run id that changes with each new
-- run; with an older mod, a new session starts after 6 h without any signal.
--
-- Run after 010. Safe to run again (it only adds what's missing; books unmarked by hand
-- in the meantime would be marked again).

-- ============================================================================
-- Small helpers (only used by the functions below)
-- ============================================================================

-- OR of two 512-byte fog masks (a may be null).
create or replace function public.fog_or(a bytea, b bytea) returns bytea
language plpgsql immutable set search_path = '' as $$
declare i int; o bytea := a;
begin
  if a is null then return b; end if;
  for i in 0 .. length(b) - 1 loop
    if get_byte(b, i) <> 0 then o := set_byte(o, i, get_byte(o, i) | get_byte(b, i)); end if;
  end loop;
  return o;
end $$;

-- Is this world point revealed on the player's explored map?
create or replace function public.fog_covers(p_player uuid, p_x double precision, p_y double precision)
returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select get_bit(f.bits, (g.gy - f.cy * 64) * 64 + (g.gx - f.cx * 64)) = 1
      from (select floor(p_x / 32)::int as gx, floor(p_y / 32)::int as gy) g
      join public.fog_chunks f
        on f.player_id = p_player
       and f.cx = floor(g.gx::numeric / 64)::int
       and f.cy = floor(g.gy::numeric / 64)::int
  ), false);
$$;

revoke execute on function public.fog_or(bytea, bytea) from public, anon, authenticated;
revoke execute on function public.fog_covers(uuid, double precision, double precision) from public, anon, authenticated;

-- ============================================================================
-- Books read
-- ============================================================================
create table if not exists public.book_reads (
  player_id  uuid not null references public.profiles (id) on delete cascade,
  book_id    uuid not null references public.books (id) on delete cascade,
  how        text not null default 'manual' check (how in ('auto', 'manual', 'found')),
  read_at    timestamptz not null default now(),
  primary key (player_id, book_id)
);
alter table public.book_reads enable row level security;
revoke all on public.book_reads from public, anon;
grant select on public.book_reads to authenticated;
drop policy if exists "book_reads: members read" on public.book_reads;
create policy "book_reads: members read" on public.book_reads
  for select to authenticated using (public.is_member());

do $$ begin
  alter publication supabase_realtime add table public.book_reads;
exception when duplicate_object then null; end $$;

-- Mark (p_read = true) or unmark one book as read by me.
create or replace function public.set_book_read(p_book uuid, p_read boolean default true)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  lx double precision; ly double precision; finder uuid;
begin
  if not public.is_member() then raise exception 'forbidden'; end if;
  if not coalesce(p_read, true) then
    delete from public.book_reads where player_id = me and book_id = p_book;
    return false;
  end if;
  select b.loc_x, b.loc_y, b.found_by into lx, ly, finder from public.books b where b.id = p_book;
  if not found then raise exception 'book not found'; end if;
  if finder is distinct from me then
    if lx is null or ly is null then raise exception 'book without a map position'; end if;
    if not public.fog_covers(me, lx, ly) then raise exception 'place not explored yet'; end if;
  end if;
  insert into public.book_reads (player_id, book_id, how)
  values (me, p_book, case when finder = me then 'found' else 'manual' end)
  on conflict do nothing;
  return true;
end $$;
revoke execute on function public.set_book_read(uuid, boolean) from public, anon;
grant execute on function public.set_book_read(uuid, boolean) to authenticated;

-- The player who found a book has read it.
create or replace function public.books_found_read() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.found_by is not null then
    insert into public.book_reads (player_id, book_id, how) values (new.found_by, new.id, 'found')
    on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists books_found_read on public.books;
create trigger books_found_read after insert or update of found_by on public.books
  for each row execute function public.books_found_read();

-- Catch-up: books each player found, then books whose spot is already explored.
insert into public.book_reads (player_id, book_id, how)
select b.found_by, b.id, 'found' from public.books b
 where b.found_by is not null
on conflict do nothing;

insert into public.book_reads (player_id, book_id, how)
select f.player_id, b.id, 'auto'
  from public.books b
  join public.fog_chunks f
    on f.cx = floor(floor(b.loc_x / 32) / 64)::int
   and f.cy = floor(floor(b.loc_y / 32) / 64)::int
 where b.loc_x is not null and b.loc_y is not null
   and get_bit(f.bits, (floor(b.loc_y / 32)::int - f.cy * 64) * 64 + (floor(b.loc_x / 32)::int - f.cx * 64)) = 1
on conflict do nothing;

-- ============================================================================
-- Current run
-- ============================================================================
create table if not exists public.player_sessions (
  player_id   uuid primary key references public.profiles (id) on delete cascade,
  run_id      text,                  -- sent by the mod (null = older mod)
  prev_run    text,                  -- the run before: late answers from it are ignored
  started_at  timestamptz not null default now()
);
create table if not exists public.session_fog (
  player_id   uuid not null references public.profiles (id) on delete cascade,
  cx          int not null,
  cy          int not null,
  bits        bytea not null check (length(bits) = 512),
  updated_at  timestamptz not null default now(),
  primary key (player_id, cx, cy)
);
create index if not exists session_fog_updated on public.session_fog (updated_at);

alter table public.player_sessions enable row level security;
alter table public.session_fog enable row level security;
revoke all on public.player_sessions, public.session_fog from public, anon;
grant select on public.player_sessions, public.session_fog to authenticated;
drop policy if exists "player_sessions: members read" on public.player_sessions;
create policy "player_sessions: members read" on public.player_sessions
  for select to authenticated using (public.is_member());
drop policy if exists "session_fog: members read" on public.session_fog;
create policy "session_fog: members read" on public.session_fog
  for select to authenticated using (public.is_member());

do $$ begin
  alter publication supabase_realtime add table public.player_sessions;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.session_fog;
exception when duplicate_object then null; end $$;

-- ============================================================================
-- track(): same as 009, plus the run id, the current-run map and books read.
-- The old 3-argument version is replaced (older mods keep working: p_run is optional).
-- ============================================================================
drop function if exists public.track(text, jsonb, int);

create or replace function public.track(p_key text, p_points jsonb, p_radius int default 200, p_run text default null)
returns int
language plpgsql security definer set search_path = '' as $$
declare
  pid uuid;
  r double precision := least(greatest(coalesce(p_radius, 200), 64), 400);
  cell constant int := 32;
  csize constant int := 64;
  run text := nullif(left(trim(coalesce(p_run, '')), 64), '');
  srun text; sprev text; last_seen timestamptz;
  stale boolean := false;
  pt jsonb;
  px double precision; py double precision;
  bx0 double precision := 'infinity'; by0 double precision := 'infinity';
  bx1 double precision := '-infinity'; by1 double precision := '-infinity';
  gx int; gy int; vcx int; vcy int; bitn int;
  keys text[] := '{}';
  masks bytea[] := '{}';
  k text; idx int; m bytea; cur bytea; prev bytea;
  bk record;
  n int;
begin
  select player_id into pid from public.tracker_keys
   where key_hash = encode(extensions.digest(coalesce(p_key, ''), 'sha256'), 'hex');
  if pid is null then raise exception 'invalid tracker key'; end if;
  if not exists (select 1 from public.profiles where id = pid and role in ('reader', 'admin')) then
    raise exception 'account not approved';
  end if;

  n := coalesce(jsonb_array_length(p_points), 0);
  if n = 0 then return 0; end if;
  if n > 200 then raise exception 'too many points'; end if;

  -- 1) current run. Locking the row also makes the sends of one player run one at a time.
  insert into public.player_sessions (player_id, run_id) values (pid, run) on conflict (player_id) do nothing;
  select s.run_id, s.prev_run into srun, sprev from public.player_sessions s where s.player_id = pid for update;
  if run is not null and run is distinct from srun and run = sprev then
    stale := true; -- a late answer from the previous run: don't restart the session for it
  elsif (run is not null and run is distinct from srun)
     or (run is null and (srun is not null
         or coalesce((select updated_at from public.player_positions where player_id = pid), '-infinity') < now() - interval '6 hours')) then
    delete from public.session_fog where player_id = pid;
    update public.player_sessions set prev_run = srun, run_id = run, started_at = now() where player_id = pid;
  end if;

  -- 2) cells revealed by these points
  for pt in select * from jsonb_array_elements(p_points) loop
    px := (pt ->> 0)::double precision;
    py := (pt ->> 1)::double precision;
    if px is null or py is null or abs(px) > 1000000 or abs(py) > 1000000 then continue; end if;
    bx0 := least(bx0, px); bx1 := greatest(bx1, px);
    by0 := least(by0, py); by1 := greatest(by1, py);
    for gy in floor((py - r) / cell)::int .. floor((py + r) / cell)::int loop
      for gx in floor((px - r) / cell)::int .. floor((px + r) / cell)::int loop
        if ((gx + 0.5) * cell - px) ^ 2 + ((gy + 0.5) * cell - py) ^ 2 > r * r then continue; end if;
        vcx := floor(gx::numeric / csize)::int;
        vcy := floor(gy::numeric / csize)::int;
        k := vcx || ',' || vcy;
        idx := array_position(keys, k);
        if idx is null then
          keys := keys || k;
          masks := masks || ('\x' || repeat('00', 512))::bytea;
          idx := array_length(keys, 1);
        end if;
        bitn := (gy - vcy * csize) * csize + (gx - vcx * csize);
        masks[idx] := set_bit(masks[idx], bitn, 1);
      end loop;
    end loop;
  end loop;

  -- 3) OR every touched chunk into the explored map and into the current run
  --    (nothing new revealed = no write = no realtime message)
  for idx in 1 .. coalesce(array_length(keys, 1), 0) loop
    vcx := split_part(keys[idx], ',', 1)::int;
    vcy := split_part(keys[idx], ',', 2)::int;
    m := masks[idx];

    select f.bits into cur from public.fog_chunks f where f.player_id = pid and f.cx = vcx and f.cy = vcy for update;
    prev := cur;
    cur := public.fog_or(cur, m);
    if cur is distinct from prev then
      insert into public.fog_chunks (player_id, cx, cy, bits, updated_at)
      values (pid, vcx, vcy, cur, now())
      on conflict (player_id, cx, cy) do update set bits = excluded.bits, updated_at = now();
    end if;

    if not stale then
      select f.bits into cur from public.session_fog f where f.player_id = pid and f.cx = vcx and f.cy = vcy for update;
      prev := cur;
      cur := public.fog_or(cur, m);
      if cur is distinct from prev then
        insert into public.session_fog (player_id, cx, cy, bits, updated_at)
        values (pid, vcx, vcy, cur, now())
        on conflict (player_id, cx, cy) do update set bits = excluded.bits, updated_at = now();
      end if;
    end if;
  end loop;

  -- 4) books whose spot the revealed area covers
  if bx0 <= bx1 then
    for bk in
      select b.id, b.loc_x, b.loc_y from public.books b
       where b.loc_x between bx0 - r - cell and bx1 + r + cell
         and b.loc_y between by0 - r - cell and by1 + r + cell
         and not exists (select 1 from public.book_reads br where br.player_id = pid and br.book_id = b.id)
    loop
      gx := floor(bk.loc_x / cell)::int;
      gy := floor(bk.loc_y / cell)::int;
      vcx := floor(gx::numeric / csize)::int;
      vcy := floor(gy::numeric / csize)::int;
      idx := array_position(keys, vcx || ',' || vcy);
      if idx is not null and get_bit(masks[idx], (gy - vcy * csize) * csize + (gx - vcx * csize)) = 1 then
        insert into public.book_reads (player_id, book_id, how) values (pid, bk.id, 'auto') on conflict do nothing;
      end if;
    end loop;
  end if;

  -- 5) secret areas the player walked through (a no-op when nothing new)
  insert into public.player_secrets (player_id, zone_id)
  select distinct pid, z.id
    from jsonb_array_elements(p_points) p
    join public.secret_zones z
      on jsonb_typeof(p -> 0) = 'number' and jsonb_typeof(p -> 1) = 'number'
     and (p ->> 0)::float8 between z.x0 and z.x1
     and (p ->> 1)::float8 between z.y0 and z.y1
  on conflict do nothing;

  -- 6) live position = last point
  px := (p_points -> -1 ->> 0)::double precision;
  py := (p_points -> -1 ->> 1)::double precision;
  if px is not null and py is not null then
    -- skip when standing still, except a heartbeat every 25 s (keeps the "live" dot)
    insert into public.player_positions (player_id, x, y, updated_at) values (pid, px, py, now())
    on conflict (player_id) do update set x = excluded.x, y = excluded.y, updated_at = now()
    where player_positions.x is distinct from excluded.x or player_positions.y is distinct from excluded.y
       or player_positions.updated_at < now() - interval '25 seconds';
  end if;
  return coalesce(array_length(keys, 1), 0);
end $$;

revoke execute on function public.track(text, jsonb, int, text) from public;
grant execute on function public.track(text, jsonb, int, text) to anon, authenticated;

notify pgrst, 'reload schema';
