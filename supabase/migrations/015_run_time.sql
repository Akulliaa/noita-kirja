-- 015: a run's time = from its start to its end, even over several days.
--
-- 1) Game left open on the end screen: older mods kept sending, so that time counted as
--    played (runs.seconds and the hourly time of the weekly recap). The updated mod stops
--    at the end of the run; this removes the time already counted after the end of past runs.
-- 2) A run continued later, after playing another one in between (a friend's solo game
--    between two Entangled Worlds evenings...): its sends were mistaken for late answers of
--    the previous run and ignored, or it became a second run. Now it continues the same run.
--
-- Run after 014. Safe to run again.

-- ============================================================================
-- 1) Time counted after the end of past runs.
-- Deaths recorded before the updated mods (put online 10 Dec 2026, 19:52 UTC) were always
-- the end of the run. Time counted after it is removed from the run and, hour by hour,
-- from the time played of the weekly recap.
-- ============================================================================
with ends as (
  select distinct on (d.run_ref) d.run_ref as run_id, d.died_at, d.run_seconds
    from public.deaths d
   where d.run_ref is not null and d.run_seconds is not null
     and d.died_at < timestamptz '2026-12-10 19:52:00+00'
   order by d.run_ref, d.died_at desc, d.id desc
), fix as (
  select r.id, r.player_id, e.died_at as d_at, r.last_at as l_at,
         e.run_seconds as keep, r.seconds - e.run_seconds as extra
    from public.runs r
    join ends e on e.run_id = r.id
   where r.last_at > e.died_at + interval '1 minute'
     and r.seconds > e.run_seconds
     and not exists (select 1 from public.deaths d2
                      where d2.run_ref = r.id and d2.died_at >= timestamptz '2026-12-10 19:52:00+00')
), per_hour as (
  -- the extra time, spread over the hours between the end and the last send
  select f.player_id, h.hour,
         sum(f.extra * extract(epoch from least(h.hour + interval '1 hour', f.l_at) - greatest(h.hour, f.d_at))::float8
                     / greatest(extract(epoch from f.l_at - f.d_at)::float8, 1)) as cut
    from fix f
    join public.play_hours h
      on h.player_id = f.player_id and h.hour < f.l_at and h.hour + interval '1 hour' > f.d_at
   group by f.player_id, h.hour
), hours_done as (
  update public.play_hours h set seconds = greatest(0, h.seconds - p.cut)
    from per_hour p
   where h.player_id = p.player_id and h.hour = p.hour
  returning h.player_id
)
update public.runs r set seconds = f.keep, last_at = f.d_at
  from fix f
 where r.id = f.id;

-- hours left completely empty
delete from public.play_hours
 where seconds < 1 and cells = 0 and new_cells = 0
   and kills = 0 and gold = 0 and shots = 0 and kicks = 0 and damage = 0;

-- ============================================================================
-- 2) track(): same as 013, except when the run id changes (step 1 below).
-- ============================================================================
create or replace function public.track(p_key text, p_points jsonb, p_radius int default 200,
                                        p_run text default null, p_stats jsonb default null)
returns int
language plpgsql security definer set search_path = '' as $$
declare
  pid uuid;
  r double precision := least(greatest(coalesce(p_radius, 200), 64), 400);
  cell constant int := 32;
  csize constant int := 64;
  run text := nullif(left(trim(coalesce(p_run, '')), 64), '');
  srun text; sprev text; sref bigint; sstart timestamptz; rlast timestamptz;
  sstats jsonb;               -- counters of the previous send of this run
  st jsonb;                   -- counters of this send (only the keys we know)
  stale boolean := false;
  dt double precision := 0;   -- time played since the previous send
  dcells int := 0;            -- cells newly covered in this run
  dnew int := 0;              -- cells never explored before
  dk double precision := 0;   -- monsters killed
  dg double precision := 0;   -- gold collected
  dsh double precision := 0;  -- spells cast
  dki double precision := 0;  -- kicks
  ddm double precision := 0;  -- damage taken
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

  if jsonb_typeof(p_stats) = 'object' then
    st := jsonb_strip_nulls(jsonb_build_object(
      't', left(p_stats ->> 't', 40),        -- one game session of the mod
      'n', public.stat_num(p_stats, 'n'),    -- send number in that session
      'kills', public.stat_num(p_stats, 'kills'),
      'gold', public.stat_num(p_stats, 'gold'),
      'shots', public.stat_num(p_stats, 'shots'),
      'kicks', public.stat_num(p_stats, 'kicks'),
      'damage', public.stat_num(p_stats, 'damage')));
  end if;

  -- 1) current run. Locking the row also makes the sends of one player run one at a time.
  insert into public.player_sessions (player_id, run_id) values (pid, run) on conflict (player_id) do nothing;
  select s.run_id, s.prev_run, s.run_ref, s.started_at, s.stats into srun, sprev, sref, sstart, sstats
    from public.player_sessions s where s.player_id = pid for update;
  if run is not null and run is distinct from srun and run = sprev
     and coalesce((select rr.last_at from public.runs rr where rr.id = sref), '-infinity') > now() - interval '2 minutes' then
    stale := true; -- a late answer from the previous run, right after the switch: don't restart the session for it
  elsif (run is not null and run is distinct from srun)
     or (run is null and (srun is not null
         or coalesce((select updated_at from public.player_positions where player_id = pid), '-infinity') < now() - interval '6 hours')) then
    delete from public.session_fog where player_id = pid;
    -- a run already recorded (continued later, maybe after playing another one): it goes on
    sref := null;
    if run is not null then
      select rr.id, rr.started_at into sref, sstart from public.runs rr
       where rr.player_id = pid and rr.run_id = run order by rr.id desc limit 1;
    end if;
    if sref is null then sstart := now(); end if;
    update public.player_sessions set prev_run = srun, run_id = run, run_ref = sref, started_at = sstart, stats = null
     where player_id = pid;
    srun := run; sstats := null;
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

    -- game counters: how much they grew since the previous send of this run
    if st is not null then
      if sstats is not null and (sstats ->> 't') is not distinct from (st ->> 't')
         and coalesce(public.stat_num(st, 'n'), 0) <= coalesce(public.stat_num(sstats, 'n'), 0) then
        null; -- an older send arriving late: its counters are already included
      else
        dk  := public.stat_delta(sstats, st, 'kills');
        dg  := public.stat_delta(sstats, st, 'gold');
        dsh := public.stat_delta(sstats, st, 'shots');
        dki := public.stat_delta(sstats, st, 'kicks');
        ddm := public.stat_delta(sstats, st, 'damage');
        update public.player_sessions set stats = st where player_id = pid;
      end if;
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
           cells = cells + dcells, new_cells = new_cells + dnew,
           kills = kills + round(dk)::bigint, gold = gold + round(dg)::bigint,
           shots = shots + round(dsh)::bigint, kicks = kicks + round(dki)::bigint, damage = damage + ddm
     where id = sref;
    if dt > 0 or dcells > 0 or dnew > 0 or dk > 0 or dg > 0 or dsh > 0 or dki > 0 or ddm > 0 then
      insert into public.play_hours as h (player_id, hour, seconds, cells, new_cells, kills, gold, shots, kicks, damage)
      values (pid, date_trunc('hour', now()), dt, dcells, dnew,
              round(dk)::bigint, round(dg)::bigint, round(dsh)::bigint, round(dki)::bigint, ddm)
      on conflict (player_id, hour) do update
        set seconds = h.seconds + excluded.seconds, cells = h.cells + excluded.cells, new_cells = h.new_cells + excluded.new_cells,
            kills = h.kills + excluded.kills, gold = h.gold + excluded.gold, shots = h.shots + excluded.shots,
            kicks = h.kicks + excluded.kicks, damage = h.damage + excluded.damage;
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

revoke execute on function public.track(text, jsonb, int, text, jsonb) from public;
grant execute on function public.track(text, jsonb, int, text, jsonb) to anon, authenticated;

notify pgrst, 'reload schema';
