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
