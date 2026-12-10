// Personal preferences saved in the user's account (table user_prefs, private).
// A local copy makes them apply instantly; the account copy follows you everywhere.
import { supabase } from './supabase';
import { auth } from './auth.svelte';

export interface MapPrefs {
  hidden: string[];       // players hidden on the global map
  includeReaders: boolean;
  showPins: boolean;
  showBooks: boolean;
  showRunes: boolean;
  showQuests: boolean;
  runOnly: boolean;       // show only what was covered in the current run
  pastAlpha: number;      // brightness of the rest of the explored map in that mode (0 = hidden)
}
export interface LibraryPrefs {
  blurUnread: boolean;    // blur the books I haven't read in the game yet
}
export interface RecapPrefs {
  seen: string | null;      // Monday (YYYY-MM-DD) of the week whose opening already showed last week's recap
  seenMonth: string | null; // 1st (YYYY-MM-DD) of the month whose opening already showed last month's recap
}
export interface Prefs { map: MapPrefs; library: LibraryPrefs; recap: RecapPrefs }

const DEFAULTS: Prefs = {
  map: { hidden: [], includeReaders: false, showPins: true, showBooks: true, showRunes: true, showQuests: true, runOnly: false, pastAlpha: 0.15 },
  library: { blurUnread: true },
  recap: { seen: null, seenMonth: null },
};

const bool = (v: unknown, d: boolean) => (typeof v === 'boolean' ? v : d);

function merge(raw: any): Prefs {
  const m = raw?.map ?? {};
  const l = raw?.library ?? {};
  const r = raw?.recap ?? {};
  const D = DEFAULTS.map;
  return {
    map: {
      hidden: Array.isArray(m.hidden) ? m.hidden.filter((x: unknown) => typeof x === 'string') : [],
      includeReaders: bool(m.includeReaders, D.includeReaders),
      showPins: bool(m.showPins, D.showPins),
      showBooks: bool(m.showBooks, D.showBooks),
      showRunes: bool(m.showRunes, D.showRunes),
      showQuests: bool(m.showQuests, D.showQuests),
      runOnly: bool(m.runOnly, D.runOnly),
      pastAlpha: typeof m.pastAlpha === 'number' && m.pastAlpha >= 0 && m.pastAlpha <= 1 ? m.pastAlpha : D.pastAlpha,
    },
    library: { blurUnread: bool(l.blurUnread, DEFAULTS.library.blurUnread) },
    recap: {
      seen: typeof r.seen === 'string' ? r.seen : null,
      seenMonth: typeof r.seenMonth === 'string' ? r.seenMonth : null,
    },
  };
}

export const prefs = $state<{ loaded: boolean; value: Prefs }>({ loaded: false, value: merge(null) });

let loadedFor: string | null = null;
let loading: Promise<void> = Promise.resolve();
const cacheKey = (uid: string) => `nk-prefs-${uid}`;

/** Load the current user's preferences (cached copy first, then the account).
 *  Resolves once the account copy is in (callers may await it). */
export function loadPrefs(): Promise<void> {
  const uid = auth.profile?.id;
  if (!uid || loadedFor === uid) return loading;
  loadedFor = uid;
  try { const c = localStorage.getItem(cacheKey(uid)); if (c) prefs.value = merge(JSON.parse(c)); } catch {}
  prefs.loaded = true;
  loading = (async () => {
    const { data, error } = await supabase.from('user_prefs').select('prefs').eq('user_id', uid).maybeSingle();
    if (error || loadedFor !== uid) return; // table missing (migration not run) → local copy only
    if (data) {
      prefs.value = merge(data.prefs);
      try { localStorage.setItem(cacheKey(uid), JSON.stringify(prefs.value)); } catch {}
    }
  })().catch(() => {});
  return loading;
}

let timer: ReturnType<typeof setTimeout> | null = null;

/** Save the preferences locally at once, and to the account a moment later (debounced). */
function save() {
  const uid = auth.profile?.id;
  if (!uid) return;
  const snapshot = JSON.parse(JSON.stringify(prefs.value));
  try { localStorage.setItem(cacheKey(uid), JSON.stringify(snapshot)); } catch {}
  if (timer) clearTimeout(timer);
  timer = setTimeout(() => {
    timer = null;
    supabase.from('user_prefs').upsert({ user_id: uid, prefs: snapshot, updated_at: new Date().toISOString() }).then(() => {});
  }, 600);
}

/** Change the map preferences and save them. */
export function setMapPrefs(patch: Partial<MapPrefs>) {
  prefs.value.map = { ...prefs.value.map, ...patch };
  save();
}

/** Change the library preferences and save them. */
export function setLibraryPrefs(patch: Partial<LibraryPrefs>) {
  prefs.value.library = { ...prefs.value.library, ...patch };
  save();
}

/** Change the weekly recap preferences and save them. */
export function setRecapPrefs(patch: Partial<RecapPrefs>) {
  prefs.value.recap = { ...prefs.value.recap, ...patch };
  save();
}
