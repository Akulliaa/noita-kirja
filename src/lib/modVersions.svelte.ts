// Which version of the tracker mod each player has downloaded (recorded by the Tracker page).
import { supabase } from './supabase';
import { liveChannel } from './realtime';
import { MOD_VERSION } from './trackerMod';

/** version null = downloaded before versions were recorded (an older one). */
export interface ModRow { player_id: string; version: string | null; downloaded_at: string }

/** error = the table isn't there yet (migration 014 not run): show nothing. */
export const mods = $state<{ items: Record<string, ModRow>; loaded: boolean; error: boolean }>({ items: {}, loaded: false, error: false });
let started = false;

async function reload() {
  const { data, error } = await supabase.from('tracker_mods').select('*');
  if (error) { if (!mods.loaded) mods.error = true; return; } // keep what we had; the next sync will retry
  const out: Record<string, ModRow> = {};
  for (const r of (data as ModRow[]) ?? []) out[r.player_id] = r;
  mods.items = out;
  mods.loaded = true;
  mods.error = false;
}

export function startModVersions() {
  if (started) return;
  started = true;
  reload();
  liveChannel('tracker-mods', (ch) => ch
    .on('postgres_changes', { event: '*', schema: 'public', table: 'tracker_mods' }, (p) => {
      if (p.eventType === 'DELETE') reload();
      else { const n = p.new as ModRow; mods.items[n.player_id] = n; }
    }), { resync: reload, pollMs: 120_000 });
}

/** Note right away a download just made (realtime confirms it a moment later). */
export function noteDownload(playerId: string) {
  mods.items[playerId] = { player_id: playerId, version: MOD_VERSION, downloaded_at: new Date().toISOString() };
}

/**
 * 'latest': this player downloaded the version of the mod the site hands out now.
 * 'old': they downloaded an older one. null: never downloaded the mod (or unknown).
 */
export function modStatus(playerId: string | undefined): 'latest' | 'old' | null {
  if (!playerId || mods.error) return null;
  const r = mods.items[playerId];
  if (!r) return null;
  return r.version === MOD_VERSION ? 'latest' : 'old';
}

// The "new version" notice can be hidden; it comes back with the next version.
const HIDE_KEY = 'modNoticeHidden';
export const notice = $state({ hidden: typeof localStorage !== 'undefined' && localStorage.getItem(HIDE_KEY) === MOD_VERSION });
export function hideNotice() {
  notice.hidden = true;
  try { localStorage.setItem(HIDE_KEY, MOD_VERSION); } catch { /* private mode */ }
}
