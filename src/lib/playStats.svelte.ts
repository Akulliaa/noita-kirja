// Game statistics (migration 012): runs, deaths and hourly activity, filled by the tracker.
import { supabase } from './supabase';
import { MAP_CELLS } from './mapMask';
import { t, i18n } from './i18n.svelte';

export interface RunRow extends Counters {
  id: number; player_id: string; run_id: string | null; started_at: string; last_at: string;
  seconds: number; cells: number; new_cells: number; deaths: number;
}
export interface DeathRow {
  id: number; player_id: string; run_ref: number | null; died_at: string; run_seconds: number | null;
  killer: string | null; killer_name: string | null; damage: string | null; damage_name: string | null; self: boolean;
}
/** Game counters (migration 013, updated mod): monsters killed, gold collected, spells cast, kicks, damage taken. */
export interface Counters { kills?: number; gold?: number; shots?: number; kicks?: number; damage?: number }
export interface HourRow extends Counters { player_id: string; hour: string; seconds: number; cells: number; new_cells: number }

const RUN_COLS = 'id,player_id,run_id,started_at,last_at,seconds,cells,new_cells,deaths';
const DEATH_COLS = 'id,player_id,run_ref,died_at,run_seconds,killer,killer_name,damage,damage_name,self';
const MIN_RUN = 60;            // shorter runs (instant restarts) are left out of the averages
const IN_PROGRESS = 5 * 60e3;  // a run with a send in the last 5 min is still being played

/** All rows of a query, 1000 at a time. */
async function fetchAll<T>(build: () => any): Promise<T[]> {
  const out: T[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await build().range(from, from + 999);
    if (error) throw error;
    out.push(...(data as T[]));
    if (data.length < 1000) return out;
  }
}

export const playStats = $state<{ loaded: boolean; error: string; runs: RunRow[]; deaths: DeathRow[] }>(
  { loaded: false, error: '', runs: [], deaths: [] });

const COUNTER_COLS = ',kills,gold,shots,kicks,damage';

/** Runs (filtered by `filter`), with the game counters when migration 013 is run. */
async function loadRuns(filter: (q: any) => any = (q) => q): Promise<RunRow[]> {
  const q = (cols: string) => fetchAll<RunRow>(() => filter(supabase.from('runs').select(cols)).order('id'));
  try { return await q(RUN_COLS + COUNTER_COLS); } catch { return q(RUN_COLS); }
}

/** Load every run and death (small tables). Called again to refresh. */
export async function loadPlayStats() {
  try {
    const [runs, deaths] = await Promise.all([
      loadRuns(),
      fetchAll<DeathRow>(() => supabase.from('deaths').select(DEATH_COLS).order('id')),
    ]);
    playStats.runs = runs;
    playStats.deaths = deaths;
    playStats.error = '';
  } catch (e: any) {
    playStats.error = e?.message ?? String(e); // migration 012 not run yet
  }
  playStats.loaded = true;
}

// ---------------------------------------------------------------------------
// Death causes
// ---------------------------------------------------------------------------
/** "$damage_fire" -> "fire" (when the game didn't give a readable name). */
const pretty = (key: string | null) => (key ?? '').replace(/^\$/, '').replace(/^(animal|damage|mat|item)_/, '').replace(/_/g, ' ').trim();

/** Same cause = same key (names follow each player's game language). */
export const causeKey = (d: DeathRow) =>
  d.self ? `self:${d.damage ?? ''}` : d.killer ? `k:${d.killer}` : `d:${d.damage ?? ''}`;

export function causeLabel(d: DeathRow): string {
  const dmg = d.damage_name || pretty(d.damage);
  if (d.self) return dmg ? t('death.selfHow', { how: dmg }) : t('death.self');
  if (d.killer === '#player') return t('death.player');
  return d.killer_name || pretty(d.killer) || dmg || t('death.unknown');
}

// ---------------------------------------------------------------------------
// A player's averages
// ---------------------------------------------------------------------------
export interface Summary {
  runs: number;              // runs of at least a minute, the one being played left out
  played: number;            // total time played (s), all runs
  avgRun: number | null;     // s
  avgLife: number | null;    // s played before dying, on average
  avgPct: number | null;     // % of the map covered per run
  bestRun: number | null;    // s
  bestPct: number | null;
  deaths: number;
  causes: { label: string; n: number }[]; // top 3
}

export function summaryOf(player: string, now = Date.now()): Summary {
  const mine = playStats.runs.filter((r) => r.player_id === player);
  const done = mine.filter((r) => r.seconds >= MIN_RUN && now - Date.parse(r.last_at) > IN_PROGRESS);
  const avg = (xs: number[]) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : null);
  const max = (xs: number[]) => (xs.length ? Math.max(...xs) : null);

  const deaths = playStats.deaths.filter((d) => d.player_id === player);
  // time lived: from the start of the run (or the previous death in it) to the death
  const lives: number[] = [];
  const byRun = new Map<number, DeathRow[]>();
  for (const d of deaths) {
    if (d.run_ref == null || d.run_seconds == null) continue;
    (byRun.get(d.run_ref) ?? byRun.set(d.run_ref, []).get(d.run_ref)!).push(d);
  }
  for (const list of byRun.values()) {
    let prev = 0;
    for (const d of list.sort((a, b) => a.run_seconds! - b.run_seconds!)) {
      lives.push(d.run_seconds! - prev);
      prev = d.run_seconds!;
    }
  }

  const groups = new Map<string, { label: string; n: number; last: number }>();
  for (const d of deaths) {
    const k = causeKey(d), at = Date.parse(d.died_at);
    const g = groups.get(k);
    if (!g) groups.set(k, { label: causeLabel(d), n: 1, last: at });
    else { g.n++; if (at >= g.last) { g.last = at; g.label = causeLabel(d); } }
  }
  const causes = [...groups.values()].sort((a, b) => b.n - a.n || b.last - a.last).slice(0, 3).map(({ label, n }) => ({ label, n }));

  const pcts = done.map((r) => (r.cells / MAP_CELLS) * 100);
  return {
    runs: done.length,
    played: mine.reduce((a, r) => a + r.seconds, 0),
    avgRun: avg(done.map((r) => r.seconds)),
    avgLife: avg(lives),
    avgPct: avg(pcts),
    bestRun: max(done.map((r) => r.seconds)),
    bestPct: max(pcts),
    deaths: deaths.length,
    causes,
  };
}

// ---------------------------------------------------------------------------
// A player's run journal
// ---------------------------------------------------------------------------
export interface JournalEntry {
  run: RunRow;
  live: boolean;       // still being played
  deaths: DeathRow[];  // in this run, oldest first (several with multiplayer revives)
  pct: number;         // % of the map covered in this run
}

/** A player's runs, newest first (instant restarts left out). */
export function journalOf(player: string, now = Date.now()): JournalEntry[] {
  const byRun = new Map<number, DeathRow[]>();
  for (const d of playStats.deaths) {
    if (d.player_id !== player || d.run_ref == null) continue;
    (byRun.get(d.run_ref) ?? byRun.set(d.run_ref, []).get(d.run_ref)!).push(d);
  }
  return playStats.runs
    .filter((r) => r.player_id === player && isRealRun(r, now))
    .sort((a, b) => Date.parse(b.started_at) - Date.parse(a.started_at))
    .map((r) => ({
      run: r,
      live: now - Date.parse(r.last_at) < IN_PROGRESS,
      deaths: (byRun.get(r.id) ?? []).sort((a, b) => Date.parse(a.died_at) - Date.parse(b.died_at)),
      pct: (r.cells / MAP_CELLS) * 100,
    }));
}

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------
/** 4380 -> "1 h 13 min", 300 -> "5 min". */
export function duration(s: number | null): string {
  if (s == null) return '—';
  if (s <= 0) return '0 min';
  const m = Math.round(s / 60);
  if (m < 1) return t('time.lessMin');
  const h = Math.floor(m / 60), mm = m % 60;
  return h ? (mm ? `${h} h ${mm} min` : `${h} h`) : `${mm} min`;
}

export const percent = (p: number | null, digits = 2) =>
  p == null ? '—' : p.toLocaleString(i18n.lang, { maximumFractionDigits: digits });

// ---------------------------------------------------------------------------
// Weekly recap
// ---------------------------------------------------------------------------
/** Monday 00:00 (local time) of the week `offset` weeks from this one. */
export function weekStart(offset = 0): Date {
  const d = new Date();
  d.setHours(0, 0, 0, 0);
  d.setDate(d.getDate() - ((d.getDay() + 6) % 7) + offset * 7);
  return d;
}

/** The 1st of the month (00:00 local time), `offset` months from this one. */
export function monthStart(offset = 0): Date {
  const d = new Date();
  d.setHours(0, 0, 0, 0);
  d.setDate(1);
  d.setMonth(d.getMonth() + offset);
  return d;
}

/** A recap covers a week (Monday → Sunday) or a calendar month. */
export type Unit = 'week' | 'month';
export const periodStart = (unit: Unit, offset: number) => (unit === 'month' ? monthStart(offset) : weekStart(offset));

export interface WeekData { hours: HourRow[]; runs: RunRow[]; deaths: DeathRow[] }

const HOUR_COLS = 'player_id,hour,seconds,cells,new_cells';

/** Hourly activity; without the game counters when migration 013 isn't run yet. */
async function loadHours(a: string, b: string): Promise<HourRow[]> {
  const q = (cols: string) => fetchAll<HourRow>(() => supabase.from('play_hours').select(cols).gte('hour', a).lt('hour', b).order('hour'));
  try { return await q(HOUR_COLS + COUNTER_COLS); } catch { return q(HOUR_COLS); }
}

/** Activity between two dates (books found / read come from the live stores). */
export async function loadWeek(from: Date, to: Date): Promise<WeekData> {
  const a = from.toISOString(), b = to.toISOString();
  const [hours, runs, deaths] = await Promise.all([
    loadHours(a, b),
    loadRuns((q) => q.gte('started_at', a).lt('started_at', b)),
    fetchAll<DeathRow>(() => supabase.from('deaths').select(DEATH_COLS).gte('died_at', a).lt('died_at', b).order('id')),
  ]);
  return { hours, runs, deaths };
}

export const isRealRun = (r: RunRow, now = Date.now()) => r.seconds >= MIN_RUN || now - Date.parse(r.last_at) < IN_PROGRESS;
