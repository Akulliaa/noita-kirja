// Weekly recap: what each player did during one week, the week's "awards", and the
// cinematic recap (opened by a button on Home, and by itself at the first visit of a new week).
import { MAP_CELLS } from './mapMask';
import { people } from './live.svelte';
import { books } from './stores';
import { reads } from './reads.svelte';
import { t, i18n, type Key } from './i18n.svelte';
import { prefs, loadPrefs, setRecapPrefs } from './prefs.svelte';
import { weekStart, loadWeek, isRealRun, duration, percent, causeKey, causeLabel, type WeekData } from './playStats.svelte';

export const STATS = ['played', 'runs', 'deaths', 'ground', 'found', 'read', 'kills', 'gold', 'shots', 'kicks', 'damage', 'longest'] as const;
export type Stat = (typeof STATS)[number];
export type PlayerWeek = { id: string } & Record<Stat, number>;

/** Members' totals between two dates (players with nothing at all are left out). */
export function playerWeeks(data: WeekData, from: Date, to: Date): PlayerWeek[] {
  const a = from.getTime(), b = to.getTime();
  const inWeek = (s: string) => { const x = Date.parse(s); return x >= a && x < b; };
  const m = new Map<string, PlayerWeek>();
  const row = (id: string) => {
    let r = m.get(id);
    if (!r) { r = { id, ...(Object.fromEntries(STATS.map((s) => [s, 0])) as Record<Stat, number>) }; m.set(id, r); }
    return r;
  };
  const now = Date.now();
  for (const h of data.hours) {
    const r = row(h.player_id);
    r.played += h.seconds; r.ground += h.new_cells;
    r.kills += h.kills ?? 0; r.gold += h.gold ?? 0; r.shots += h.shots ?? 0; r.kicks += h.kicks ?? 0; r.damage += h.damage ?? 0;
  }
  for (const x of data.runs) {
    if (!isRealRun(x, now)) continue;
    const r = row(x.player_id);
    r.runs++;
    r.longest = Math.max(r.longest, x.seconds);
  }
  for (const d of data.deaths) row(d.player_id).deaths++;
  for (const bk of books.state.items) if (bk.found_by && inWeek(bk.created_at)) row(bk.found_by).found++;
  for (const [pid, list] of Object.entries(reads.by))
    for (const rd of Object.values(list)) if (inWeek(rd.read_at)) row(pid).read++;
  const members = new Set(people.state.items.filter((p) => p.role !== 'pending').map((p) => p.id));
  return [...m.values()]
    .filter((r) => members.has(r.id) && STATS.some((s) => r[s] > 0))
    .sort((x, y) => y.played - x.played || y.read + y.found - (x.read + x.found));
}

/** Every member at zero: a quiet week is still shown (everyone tied at 0). */
export function zeroWeeks(): PlayerWeek[] {
  const zero = Object.fromEntries(STATS.map((s) => [s, 0])) as Record<Stat, number>;
  return people.state.items.filter((p) => p.role !== 'pending').map((p) => ({ id: p.id, ...zero }));
}

// ---------------------------------------------------------------------------
// Awards (one slide each in the cinematic recap, in this order)
// ---------------------------------------------------------------------------
export interface Award { id: Stat; icon: string; color: string }
export const AWARDS: Award[] = [
  { id: 'played', icon: '⏳', color: '#ffd97a' },
  { id: 'ground', icon: '🧭', color: '#5fd3ff' },
  { id: 'kills', icon: '⚔️', color: '#ff5a4f' },
  { id: 'gold', icon: '💰', color: '#ffc83d' },
  { id: 'shots', icon: '✨', color: '#b46cff' },
  { id: 'kicks', icon: '🦶', color: '#ff8a3d' },
  { id: 'longest', icon: '🛡️', color: '#8dff6a' },
  { id: 'runs', icon: '🎲', color: '#6fb8ff' },
  { id: 'damage', icon: '🩸', color: '#ff4d6d' },
  { id: 'deaths', icon: '💀', color: '#c9b8ff' },
  { id: 'found', icon: '📚', color: '#e2b450' },
  { id: 'read', icon: '📖', color: '#f0dcae' },
];

/** A text with a count: {n} = the number, {s} = "s" when the word takes the plural. */
export function counted(key: Key, v: number): string {
  const n = Math.round(v);
  const many = i18n.lang === 'fr' ? n > 1 : n !== 1;
  return t(key, { n: n.toLocaleString(i18n.lang), s: many ? 's' : '' });
}

/** A value of one statistic, ready to display ("427 monsters", "1 h 20 min", "+0.42 % of the map"…). */
export function fmtStat(id: Stat, v: number): string {
  switch (id) {
    case 'played': case 'longest': return duration(v);
    case 'ground': return t('cine.v.ground', { p: percent((v / MAP_CELLS) * 100) });
    case 'damage': return counted('cine.v.damage', v * 25); // the game counts health in units of 25
    default: return counted(`cine.v.${id}` as Key, v);
  }
}

export interface Ranked { id: string; v: number; rank: number }

/** Players with a value for this statistic, best first (equal values share a rank). */
export function ranking(rows: PlayerWeek[], id: Stat): Ranked[] {
  const list = rows.filter((r) => r[id] > 0).map((r) => ({ id: r.id, v: r[id], rank: 0 })).sort((a, b) => b.v - a.v);
  for (const x of list) x.rank = 1 + list.filter((y) => y.v > x.v).length;
  return list;
}

/** Totals of the group. */
export const totalsOf = (rows: PlayerWeek[]) =>
  Object.fromEntries(STATS.map((s) => [s, rows.reduce((a, r) => a + r[s], 0)])) as Record<Stat, number>;

/** 1 → "1ᵉʳ" / "1st". */
export function ordinal(n: number): string {
  if (i18n.lang === 'fr') return n === 1 ? '1ᵉʳ' : `${n}ᵉ`;
  const s = n % 100 >= 11 && n % 100 <= 13 ? 'th' : (['th', 'st', 'nd', 'rd'][n % 10] ?? 'th');
  return `${n}${s}`;
}

// ---------------------------------------------------------------------------
// Compared with the previous week
// ---------------------------------------------------------------------------
/** Statistics where going down is the good news. */
export const LOWER_IS_BETTER: ReadonlySet<Stat> = new Set<Stat>(['deaths', 'damage']);

export interface Delta { text: string; good: boolean | null; title: string }

/** "▲ 40 %" / "▼ 50 %" / "new"; null when there is nothing to compare (prev undefined = not loaded). */
export function deltaOf(id: Stat, cur: number, prev: number | undefined): Delta | null {
  if (prev === undefined || (!cur && !prev)) return null;
  const title = t('cmp.vs', { v: prev ? fmtStat(id, prev) : '—' });
  if (!prev) return { text: t('cmp.new'), good: null, title };
  const p = Math.round(((cur - prev) / prev) * 100);
  if (!p) return { text: '=', good: null, title };
  return { text: `${p > 0 ? '▲' : '▼'} ${Math.abs(p).toLocaleString(i18n.lang)} %`, good: p > 0 !== LOWER_IS_BETTER.has(id), title };
}

// ---------------------------------------------------------------------------
// Inseparable duo: time two players spent in the game during the same hours
// ---------------------------------------------------------------------------
export interface Duo { a: string; b: string; v: number }
const DUO_MIN = 10 * 60; // less than 10 min together isn't a duo
export const DUO_COLOR = '#ff7ad9';
export const NEMESIS_COLOR = '#ff3b30';

/** Pairs of players by time played in the same hours, best first. */
export function duos(data: WeekData, rows: PlayerWeek[]): Duo[] {
  const members = new Set(rows.map((r) => r.id));
  const byHour = new Map<string, { id: string; s: number }[]>();
  for (const h of data.hours) {
    if (!members.has(h.player_id) || h.seconds <= 0) continue;
    const k = String(Date.parse(h.hour));
    (byHour.get(k) ?? byHour.set(k, []).get(k)!).push({ id: h.player_id, s: h.seconds });
  }
  const pairs = new Map<string, Duo>();
  for (const list of byHour.values()) {
    for (let i = 0; i < list.length; i++) {
      for (let j = i + 1; j < list.length; j++) {
        const [x, y] = list[i].id < list[j].id ? [list[i], list[j]] : [list[j], list[i]];
        const k = `${x.id}|${y.id}`;
        const d = pairs.get(k) ?? pairs.set(k, { a: x.id, b: y.id, v: 0 }).get(k)!;
        d.v += Math.min(x.s, y.s);
      }
    }
  }
  return [...pairs.values()].filter((d) => d.v >= DUO_MIN).sort((p, q) => q.v - p.v);
}

/** What killed the group the most this week. */
export interface Nemesis { label: string; n: number; victims: { id: string; n: number }[] }
export function nemesisOf(data: WeekData, rows: PlayerWeek[]): Nemesis | null {
  const members = new Set(rows.map((r) => r.id));
  const groups = new Map<string, { label: string; n: number; last: number; by: Map<string, number> }>();
  for (const d of data.deaths) {
    if (!members.has(d.player_id)) continue;
    const k = causeKey(d), at = Date.parse(d.died_at);
    let g = groups.get(k);
    if (!g) groups.set(k, (g = { label: causeLabel(d), n: 0, last: at, by: new Map() }));
    g.n++;
    if (at >= g.last) { g.last = at; g.label = causeLabel(d); }
    g.by.set(d.player_id, (g.by.get(d.player_id) ?? 0) + 1);
  }
  const best = [...groups.values()].sort((a, b) => b.n - a.n || b.last - a.last)[0];
  if (!best) return null;
  return { label: best.label, n: best.n, victims: [...best.by].map(([id, n]) => ({ id, n })).sort((a, b) => b.n - a.n) };
}

/** The awards of a period, in the order of the film (categories nobody scored in are left out). */
export type Entry =
  | { kind: 'award'; award: Award; winners: Ranked[]; rest: Ranked[]; ranked: number }
  | { kind: 'duo'; duo: Duo; rest: Duo[] }
  | { kind: 'nemesis'; nem: Nemesis };

export function awardsOf(rows: PlayerWeek[], data: WeekData, quiet = false): Entry[] {
  // quiet week: every category, everyone tied at zero (no duo, no nemesis without anything played)
  if (quiet) {
    return AWARDS.map((award) => ({
      kind: 'award' as const, award, winners: rows.map((r) => ({ id: r.id, v: 0, rank: 1 })), rest: [], ranked: rows.length,
    }));
  }
  const out: Entry[] = [];
  for (const award of AWARDS) {
    const r = ranking(rows, award.id);
    if (r.length) out.push({ kind: 'award', award, winners: r.filter((x) => x.rank === 1), rest: r.filter((x) => x.rank > 1).slice(0, 4), ranked: r.length });
    if (award.id === 'played') {
      const d = duos(data, rows);
      if (d.length) out.push({ kind: 'duo', duo: d[0], rest: d.slice(1, 3) });
    }
    if (award.id === 'deaths') {
      const nem = nemesisOf(data, rows);
      if (nem) out.push({ kind: 'nemesis', nem });
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// All time, and the trophies of every finished week
// ---------------------------------------------------------------------------
export const ALL_FROM = new Date(0);
export const allTo = () => weekStart(1);

/** Monday 00:00 (local time) of the week of a date. */
export function mondayOf(d: Date): Date {
  const m = new Date(d);
  m.setHours(0, 0, 0, 0);
  m.setDate(m.getDate() - ((m.getDay() + 6) % 7));
  return m;
}

/** The part of the data between two dates. */
export function sliceData(d: WeekData, from: Date, to: Date): WeekData {
  const a = from.getTime(), b = to.getTime();
  const inside = (s: string) => { const x = Date.parse(s); return x >= a && x < b; };
  return {
    hours: d.hours.filter((h) => inside(h.hour)),
    runs: d.runs.filter((r) => inside(r.started_at)),
    deaths: d.deaths.filter((x) => inside(x.died_at)),
  };
}

let allCache: { at: number; p: Promise<WeekData> } | null = null;

/** Everything recorded since the beginning (kept 2 minutes, shared by the pages). */
export function loadAll(): Promise<WeekData> {
  if (!allCache || Date.now() - allCache.at > 120e3) {
    const p = loadWeek(ALL_FROM, allTo());
    allCache = { at: Date.now(), p };
    p.catch(() => { if (allCache?.p === p) allCache = null; });
  }
  return allCache.p;
}

/** Date of the first thing recorded (activity, books found or read). */
export function firstDate(d: WeekData): Date | null {
  let min = Infinity;
  const see = (s: string | null | undefined) => { if (s) { const x = Date.parse(s); if (x < min) min = x; } };
  for (const h of d.hours) see(h.hour);
  for (const r of d.runs) see(r.started_at);
  for (const x of d.deaths) see(x.died_at);
  for (const bk of books.state.items) if (bk.found_by) see(bk.created_at);
  for (const list of Object.values(reads.by)) for (const rd of Object.values(list)) see(rd.read_at);
  return min === Infinity ? null : new Date(min);
}

export type TrophyId = Stat | 'duo';
export interface Trophy { id: TrophyId; week: Date }

/** Weekly trophies per player: first place in a category of a finished week, ahead of at least one other ranked
 *  player (a tie between everyone gives nothing). */
export function trophiesOf(all: WeekData): Map<string, Trophy[]> {
  const out = new Map<string, Trophy[]>();
  const add = (pid: string, tr: Trophy) => (out.get(pid) ?? out.set(pid, []).get(pid)!).push(tr);
  const first = firstDate(all);
  if (!first) return out;
  const end = weekStart(0).getTime();
  for (let w = mondayOf(first); w.getTime() < end; ) {
    const next = new Date(w);
    next.setDate(next.getDate() + 7);
    const sub = sliceData(all, w, next);
    const rows = playerWeeks(sub, w, next);
    if (rows.length >= 2) {
      for (const e of awardsOf(rows, sub)) {
        if (e.kind === 'award' && e.winners.length < e.ranked) for (const x of e.winners) add(x.id, { id: e.award.id, week: w });
        else if (e.kind === 'duo') { add(e.duo.a, { id: 'duo', week: w }); add(e.duo.b, { id: 'duo', week: w }); }
      }
    }
    w = next;
  }
  return out;
}

export const trophyIcon = (id: TrophyId) => (id === 'duo' ? '🤝' : AWARDS.find((a) => a.id === id)!.icon);
export const trophyName = (id: TrophyId) => t(`cine.cat.${id}` as Key);
export const weekName = (w: Date) =>
  t('trophy.week', { d: w.toLocaleDateString(i18n.lang === 'fr' ? 'fr-FR' : 'en-GB', { day: 'numeric', month: 'short' }) });

// ---------------------------------------------------------------------------
// The cinematic recap
// ---------------------------------------------------------------------------
/** offset: week to show (0 = this week, -1 = last week); null = this week, or last week if this one is empty. */
export const cinema = $state<{ open: boolean; offset: number | null }>({ open: false, offset: null });

export function openRecap(offset: number | null = null) {
  cinema.offset = offset;
  cinema.open = true;
}
export const closeRecap = () => { cinema.open = false; };

export const hasActivity = (d: WeekData) => d.hours.length > 0 || d.runs.length > 0 || d.deaths.length > 0;

const dayKey = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

let autoChecked = false;

/** First visit of a new week (from Monday): play last week's recap, once per account. */
export async function autoRecap() {
  if (autoChecked) return;
  autoChecked = true;
  await loadPrefs();
  const key = dayKey(weekStart(0));
  if (prefs.value.recap.seen === key) return;
  let data: WeekData;
  try { data = await loadWeek(weekStart(-1), weekStart(0)); } catch { return; } // statistics not available (yet)
  setRecapPrefs({ seen: key });
  if (hasActivity(data) && !cinema.open) openRecap(-1);
}
