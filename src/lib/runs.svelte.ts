// Each player's current run (migration 011): what the tracker revealed since that run started.
// Loaded only when the map's "current run only" option is used.
import { supabase } from './supabase';
import { liveChannel } from './realtime';
import { fromHex, type FogGrid } from './fog';

export interface PlayerRun { player_id: string; run_id: string | null; started_at: string }
type Row = { player_id: string; cx: number; cy: number; bits: string; updated_at: string };

export const runs = $state<{ loaded: boolean; version: number; error: string; items: Record<string, PlayerRun> }>(
  { loaded: false, version: 0, error: '', items: {} });
export const runGrids = new Map<string, FogGrid>(); // playerId -> grid of the current run (not reactive: watch runs.version)

let started = false;
let newest = 0; // most recent updated_at seen (ms), for incremental syncs
const ms = (s?: string) => { const t = s ? Date.parse(s) : NaN; return Number.isFinite(t) ? t : 0; };
const COLS = 'player_id,cx,cy,bits,updated_at';

/** Add a chunk to its player's run. Within a run chunks only grow, so OR-ing is always safe. */
function put(r: Row): boolean {
  const run = runs.items[r.player_id];
  if (run && ms(r.updated_at) < ms(run.started_at)) return false; // late event from the previous run
  let g = runGrids.get(r.player_id);
  if (!g) { g = new Map(); runGrids.set(r.player_id, g); }
  const k = `${r.cx},${r.cy}`, m = fromHex(r.bits), cur = g.get(k);
  if (cur) for (let i = 0; i < m.length; i++) cur[i] |= m[i];
  else g.set(k, m);
  newest = Math.max(newest, ms(r.updated_at));
  return true;
}

async function fetchRuns(): Promise<Record<string, PlayerRun>> {
  const { data, error } = await supabase.from('player_sessions').select('player_id,run_id,started_at');
  if (error) throw error;
  return Object.fromEntries((data as PlayerRun[]).map((s) => [s.player_id, s]));
}

async function fetchChunks(player?: string): Promise<Row[]> {
  const out: Row[] = [];
  for (let from = 0; ; from += 1000) {
    let q = supabase.from('session_fog').select(COLS);
    if (player) q = q.eq('player_id', player);
    const { data, error } = await q.order('player_id').order('cx').order('cy').range(from, from + 999);
    if (error) throw error;
    out.push(...(data as Row[]));
    if (data.length < 1000) break;
  }
  return out;
}

async function reload() {
  try {
    const items = await fetchRuns();
    const rows = await fetchChunks();
    runs.items = items;
    runGrids.clear();
    newest = 0;
    for (const r of rows) put(r);
    runs.error = '';
  } catch (e: any) {
    runs.error = e?.message ?? String(e);
  }
  runs.loaded = true;
  runs.version++;
}

/** A player started a new run: forget the old one and fetch the new one. */
async function restart(player: string) {
  runGrids.delete(player);
  runs.version++;
  try { for (const r of await fetchChunks(player)) put(r); } catch {}
  runs.version++;
}

/** Missed events / reconnection: runs that restarted are refetched, other chunks incrementally. */
async function sync() {
  if (!runs.loaded) return reload();
  try {
    const items = await fetchRuns();
    const restarted = Object.keys(items).filter((id) => runs.items[id]?.started_at !== items[id].started_at);
    runs.items = items;
    for (const id of restarted) await restart(id);
    const since = new Date(Math.max(0, newest - 120_000)).toISOString(); // margin for slow transactions
    const { data, error } = await supabase.from('session_fog').select(COLS).gt('updated_at', since).order('updated_at').limit(1000);
    if (error) return;
    if (data.length >= 1000) return reload();
    for (const r of data as Row[]) put(r);
    runs.version++;
  } catch {}
}

export function startRuns() {
  if (started) return;
  started = true;
  reload();
  let timer: ReturnType<typeof setTimeout> | null = null;
  const bump = () => { if (!timer) timer = setTimeout(() => { timer = null; runs.version++; }, 250); };
  const onChunk = (p: { new: unknown }) => { if (put(p.new as Row)) bump(); };
  // DELETEs (old runs being cleared) are not needed: a new started_at tells us.
  liveChannel('runs', (ch) => ch
    .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'session_fog' }, onChunk)
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'session_fog' }, onChunk)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'player_sessions' }, (p) => {
      const n = p.new as PlayerRun | undefined;
      if (!n?.player_id) return;
      const was = runs.items[n.player_id]?.started_at;
      runs.items[n.player_id] = n;
      if (was !== n.started_at) restart(n.player_id);
    }), { resync: sync, pollMs: 60_000 });
}
