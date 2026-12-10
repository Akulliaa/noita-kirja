-- 012: game statistics.
--
--   runs        one row per run: time played, share of the map covered, deaths.
--               Time played = time between two tracker sends less than 90 s apart
--               (the game paused or closed for longer doesn't count).
--   deaths      each death and what caused it (sent by the updated mod).
--   play_hours  time played and ground covered per player and per hour (weekly recap).
--
-- Also: 011 dated the books it marked as read on the day it ran; they get the date
-- the book was added instead, so this week's recap isn't flooded by them.
--
-- Run after 011. Needs Postgres 14 or newer (Supabase: 15+). Safe to run again.

-- Stops here (before changing anything) if the database is too old for bit_count().
do $$ begin perform bit_count('\x01'::bytea); end $$;

-- ============================================================================
-- Helper: explored cells of a 64×64 chunk mask that lie inside the map rectangle
-- (same rectangle as the site's percentages: src/lib/mapMask.ts).
-- ============================================================================
create or replace function public.fog_count_in_map(p_bits bytea, p_cx int, p_cy int) returns int
language plpgsql immutable set search_path = '' as $$
declare
  gx0 constant int := -1680; gx1 constant int := 1680;  -- cell columns [gx0, gx1)
  gy0 constant int := -992;  gy1 constant int := 1312;  -- cell rows    [gy0, gy1)
  x0 int := p_cx * 64; y0 int := p_cy * 64;
  lx0 int; lx1 int; ly0 int; ly1 int; i int; j int; n int := 0;
begin
  if p_bits is null then return 0; end if;
  if x0 >= gx0 and x0 + 64 <= gx1 and y0 >= gy0 and y0 + 64 <= gy1 then
    return bit_count(p_bits)::int; -- whole chunk inside
  end if;
  lx0 := greatest(gx0 - x0, 0); lx1 := least(gx1 - x0, 64);
  ly0 := greatest(gy0 - y0, 0); ly1 := least(gy1 - y0, 64);
  if lx0 >= lx1 or ly0 >= ly1 then return 0; end if; -- whole chunk outside
  for j in ly0 .. ly1 - 1 loop
    for i in lx0 .. lx1 - 1 loop
      n := n + get_bit(p_bits, j * 64 + i);
    end loop;
  end loop;
  return n;
end $$;
revoke execute on function public.fog_count_in_map(bytea, int, int) from public, anon, authenticated;

-- ============================================================================
-- Tables
-- ============================================================================
create table if not exists public.runs (
  id          bigint generated always as identity primary key,
  player_id   uuid not null references public.profiles (id) on delete cascade,
  run_id      text,                                -- id sent by the mod (null = older mod)
  started_at  timestamptz not null default now(),
  last_at     timestamptz not null default now(),  -- last tracker send in this run
  seconds     double precision not null default 0, -- time played
  cells       int not null default 0,              -- map cells covered in this run
  new_cells   int not null default 0,              -- of which never explored before by this player
  deaths      int not null default 0
);
create index if not exists runs_player on public.runs (player_id, started_at);
create index if not exists runs_started on public.runs (started_at);

alter table public.player_sessions add column if not exists run_ref bigint references public.runs (id) on delete set null;

create table if not exists public.deaths (
  id           bigint generated always as identity primary key,
  player_id    uuid not null references public.profiles (id) on delete cascade,
  run_ref      bigint references public.runs (id) on delete set null,
  died_at      timestamptz not null default now(),
  run_seconds  double precision,   -- time played in the run when it happened
  killer       text,               -- game name key of who killed ("$..."), null if nobody
  killer_name  text,               -- the same, in the player's game language
  damage       text,               -- kind of damage (game key)
  damage_name  text,
  self         boolean not null default false, -- killed by their own doing
  x            double precision,
  y            double precision
);
create index if not exists deaths_player on public.deaths (player_id, died_at);
create index if not exists deaths_at on public.deaths (died_at);

create table if not exists public.play_hours (
  player_id   uuid not null references public.profiles (id) on delete cascade,
  hour        timestamptz not null,
  seconds     double precision not null default 0,
  cells       int not null default 0,
  new_cells   int not null default 0,
  primary key (player_id, hour)
);
create index if not exists play_hours_hour on public.play_hours (hour);

alter table public.runs enable row level security;
alter table public.deaths enable row level security;
alter table public.play_hours enable row level security;
revoke all on public.runs, public.deaths, public.play_hours from public, anon;
grant select on public.runs, public.deaths, public.play_hours to authenticated;
drop policy if exists "runs: members read" on public.runs;
create policy "runs: members read" on public.runs for select to authenticated using (public.is_member());
drop policy if exists "deaths: members read" on public.deaths;
create policy "deaths: members read" on public.deaths for select to authenticated using (public.is_member());
drop policy if exists "play_hours: members read" on public.play_hours;
create policy "play_hours: members read" on public.play_hours for select to authenticated using (public.is_member());

-- Runs already in progress (since 011): give them a row (time played starts counting now).
do $$
declare s record; rid bigint;
begin
  for s in select * from public.player_sessions where run_ref is null loop
    insert into public.runs (player_id, run_id, started_at, last_at, cells)
    values (s.player_id, s.run_id, s.started_at, s.started_at,
            (select coalesce(sum(public.fog_count_in_map(f.bits, f.cx, f.cy)), 0) from public.session_fog f where f.player_id = s.player_id))
    returning id into rid;
    update public.player_sessions set run_ref = rid where player_id = s.player_id;
  end loop;
end $$;

-- Books marked as read by 011's catch-up carry the moment 011 ran (the first reads ever):
-- date them to when the book was added.
with b0 as (select min(read_at) as t from public.book_reads)
update public.book_reads br set read_at = b.created_at
  from public.books b, b0
 where br.book_id = b.id and br.read_at <= b0.t + interval '1 minute'
   and br.how in ('found', 'auto') and b.created_at < br.read_at;

-- ============================================================================
-- track(): same as 011, plus the run statistics.
-- ============================================================================
create or replace function public.track(p_key text, p_points jsonb, p_radius int default 200, p_run text default null)
returns int
language plpgsql security definer set search_path = '' as $$
declare
  pid uuid;
  r double precision := least(greatest(coalesce(p_radius, 200), 64), 400);
  cell constant int := 32;
  csize constant int := 64;
  run text := nullif(left(trim(coalesce(p_run, '')), 64), '');
  srun text; sprev text; sref bigint; sstart timestamptz; rlast timestamptz;
  stale boolean := false;
  dt double precision := 0;   -- time played since the previous send
  dcells int := 0;            -- cells newly covered in this run
  dnew int := 0;              -- cells never explored before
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
  select s.run_id, s.prev_run, s.run_ref, s.started_at into srun, sprev, sref, sstart
    from public.player_sessions s where s.player_id = pid for update;
  if run is not null and run is distinct from srun and run = sprev then
    stale := true; -- a late answer from the previous run: don't restart the session for it
  elsif (run is not null and run is distinct from srun)
     or (run is null and (srun is not null
         or coalesce((select updated_at from public.player_positions where player_id = pid), '-infinity') < now() - interval '6 hours')) then
    delete from public.session_fog where player_id = pid;
    update public.player_sessions set prev_run = srun, run_id = run, started_at = now() where player_id = pid;
    srun := run; sref := null; sstart := now();
  end if;

  if not stale then
    if sref is not null then
      select rr.last_at into rlast from public.runs rr where rr.id = sref;
      if not found then sref := null; end if;
    end if;
    if sref is null then
      insert into public.runs (player_id, run_id, started_at, last_at, cells)
      values (pid, srun, sstart, now(),
              (select coalesce(sum(public.fog_count_in_map(f.bits, f.cx, f.cy)), 0) from public.session_fog f where f.player_id = pid))
      returning id into sref;
      update public.player_sessions set run_ref = sref where player_id = pid;
    else
      dt := extract(epoch from now() - rlast);
      if dt is null or dt < 0 or dt > 90 then dt := 0; end if; -- paused / closed / out of order
    end if;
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
      dnew := dnew + public.fog_count_in_map(cur, vcx, vcy) - public.fog_count_in_map(prev, vcx, vcy);
      insert into public.fog_chunks (player_id, cx, cy, bits, updated_at)
      values (pid, vcx, vcy, cur, now())
      on conflict (player_id, cx, cy) do update set bits = excluded.bits, updated_at = now();
    end if;

    if not stale then
      select f.bits into cur from public.session_fog f where f.player_id = pid and f.cx = vcx and f.cy = vcy for update;
      prev := cur;
      cur := public.fog_or(cur, m);
      if cur is distinct from prev then
        dcells := dcells + public.fog_count_in_map(cur, vcx, vcy) - public.fog_count_in_map(prev, vcx, vcy);
        insert into public.session_fog (player_id, cx, cy, bits, updated_at)
        values (pid, vcx, vcy, cur, now())
        on conflict (player_id, cx, cy) do update set bits = excluded.bits, updated_at = now();
      end if;
    end if;
  end loop;

  -- 4) run statistics (one small write per send)
  if not stale then
    update public.runs
       set last_at = greatest(last_at, now()), seconds = seconds + dt,
           cells = cells + dcells, new_cells = new_cells + dnew
     where id = sref;
    if dt > 0 or dcells > 0 or dnew > 0 then
      insert into public.play_hours as h (player_id, hour, seconds, cells, new_cells)
      values (pid, date_trunc('hour', now()), dt, dcells, dnew)
      on conflict (player_id, hour) do update
        set seconds = h.seconds + excluded.seconds, cells = h.cells + excluded.cells, new_cells = h.new_cells + excluded.new_cells;
    end if;
  end if;

  -- 5) books whose spot the revealed area covers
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

  -- 6) secret areas the player walked through (a no-op when nothing new)
  insert into public.player_secrets (player_id, zone_id)
  select distinct pid, z.id
    from jsonb_array_elements(p_points) p
    join public.secret_zones z
      on jsonb_typeof(p -> 0) = 'number' and jsonb_typeof(p -> 1) = 'number'
     and (p ->> 0)::float8 between z.x0 and z.x1
     and (p ->> 1)::float8 between z.y0 and z.y1
  on conflict do nothing;

  -- 7) live position = last point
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

-- ============================================================================
-- track_death(): the mod reports a death and its cause.
-- ============================================================================
create or replace function public.track_death(
  p_key text, p_run text default null,
  p_killer text default null, p_killer_name text default null,
  p_damage text default null, p_damage_name text default null,
  p_self boolean default false,
  p_x double precision default null, p_y double precision default null)
returns int
language plpgsql security definer set search_path = '' as $$
declare
  pid uuid;
  run text := nullif(left(trim(coalesce(p_run, '')), 64), '');
  srun text; sref bigint; secs double precision;
  clean text[];
begin
  select player_id into pid from public.tracker_keys
   where key_hash = encode(extensions.digest(coalesce(p_key, ''), 'sha256'), 'hex');
  if pid is null then raise exception 'invalid tracker key'; end if;
  if not exists (select 1 from public.profiles where id = pid and role in ('reader', 'admin')) then
    raise exception 'account not approved';
  end if;

  select s.run_id, s.run_ref into srun, sref from public.player_sessions s where s.player_id = pid for update;
  if run is not null and run is distinct from srun then sref := null; end if; -- not the run the site knows

  -- the same death can be reported twice (two detectors in the mod, retries)
  if exists (select 1 from public.deaths d where d.player_id = pid and d.died_at > now() - interval '15 seconds') then
    return 0;
  end if;

  if sref is not null then
    update public.runs set deaths = deaths + 1 where id = sref returning seconds into secs;
  end if;

  clean := array[p_killer, p_killer_name, p_damage, p_damage_name];
  for i in 1 .. 4 loop clean[i] := nullif(left(trim(coalesce(clean[i], '')), 100), ''); end loop;

  insert into public.deaths (player_id, run_ref, run_seconds, killer, killer_name, damage, damage_name, self, x, y)
  values (pid, sref, secs, clean[1], clean[2], clean[3], clean[4], coalesce(p_self, false),
          case when abs(p_x) <= 1000000 then p_x end, case when abs(p_y) <= 1000000 then p_y end);
  return 1;
end $$;

revoke execute on function public.track_death(text, text, text, text, text, text, boolean, double precision, double precision) from public;
grant execute on function public.track_death(text, text, text, text, text, text, boolean, double precision, double precision) to anon, authenticated;

notify pgrst, 'reload schema';
