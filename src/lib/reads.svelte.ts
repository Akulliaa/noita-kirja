// Books each player has read in the game (table book_reads, migration 011).
// The tracker marks them by itself; the button on a book page needs its spot explored.
import { supabase } from './supabase';
import { liveChannel } from './realtime';
import { auth } from './auth.svelte';
import { prefs } from './prefs.svelte';
import { fog, grids } from './fogStore.svelte';
import { CELL, CHUNK, fromHex, getCell } from './fog';
import { sfx } from './sound.svelte';
import type { Book } from './types';

export type ReadHow = 'auto' | 'manual' | 'found';
export interface BookRead { player_id: string; book_id: string; how: ReadHow; read_at: string }

export const reads = $state<{
  loaded: boolean;
  by: Record<string, Record<string, BookRead>>; // player -> book -> read
  toast: string | null;                          // book I just read (marked by the tracker)
}>({ loaded: false, by: {}, toast: null });

let started = false;
let toastTimer: ReturnType<typeof setTimeout> | null = null;

async function reload() {
  const out: Record<string, Record<string, BookRead>> = {};
  for (let from = 0; ; from += 1000) {
    const { data, error } = await supabase.from('book_reads').select('player_id,book_id,how,read_at').range(from, from + 999);
    if (error) { reads.loaded = true; return; } // migration 011 not run yet, or offline: keep what we had
    for (const r of data as BookRead[]) (out[r.player_id] ??= {})[r.book_id] = r;
    if (data.length < 1000) break;
  }
  reads.by = out;
  reads.loaded = true;
}

function announce(bookId: string) {
  reads.toast = bookId;
  if (toastTimer) clearTimeout(toastTimer);
  toastTimer = setTimeout(() => (reads.toast = null), 7000);
  sfx('page');
}

export function startReads() {
  if (started) return;
  started = true;
  reload();
  liveChannel('reads', (ch) => ch
    .on('postgres_changes', { event: '*', schema: 'public', table: 'book_reads' }, (p) => {
      if (p.eventType === 'DELETE') {
        const o = p.old as Partial<BookRead>;
        if (o.player_id && o.book_id) delete reads.by[o.player_id]?.[o.book_id];
        else reload();
        return;
      }
      const r = p.new as BookRead;
      const isNew = !reads.by[r.player_id]?.[r.book_id];
      (reads.by[r.player_id] ??= {})[r.book_id] = r;
      if (isNew && r.how === 'auto' && r.player_id === auth.profile?.id) announce(r.book_id);
    }), { resync: reload });
}

export const readOf = (player: string | null | undefined, book: string): BookRead | undefined =>
  player ? reads.by[player]?.[book] : undefined;
export const myRead = (book: string) => readOf(auth.profile?.id, book);
export const readCount = (player: string) => Object.keys(reads.by[player] ?? {}).length;

/** Hide this book's text? (option on and not read by me yet; hidden until we know) */
export function isBlurred(book: Book) {
  if (!prefs.value.library.blurUnread) return false;
  if (!reads.loaded) return true;
  return !myRead(book.id);
}

/** Is the book's spot explored on my map? Uses the loaded map, else fetches just that chunk. */
export async function spotExplored(book: Book): Promise<boolean> {
  const me = auth.profile?.id;
  if (!me || book.loc_x === null || book.loc_y === null) return false;
  const gx = Math.floor(book.loc_x / CELL), gy = Math.floor(book.loc_y / CELL);
  const mine = grids.get(me);
  if (fog.loaded && mine) return getCell(mine, gx, gy);
  const cx = Math.floor(gx / CHUNK), cy = Math.floor(gy / CHUNK);
  const { data } = await supabase.from('fog_chunks').select('bits').eq('player_id', me).eq('cx', cx).eq('cy', cy).maybeSingle();
  if (!data) return false;
  return getCell(new Map([[`${cx},${cy}`, fromHex(data.bits as unknown as string)]]), gx, gy);
}

/** Mark / unmark a book as read by me. Returns an error message, or null. */
export async function setRead(bookId: string, read: boolean): Promise<string | null> {
  const { error } = await supabase.rpc('set_book_read', { p_book: bookId, p_read: read });
  if (error) return error.message;
  const me = auth.profile?.id;
  if (me) {
    if (read) (reads.by[me] ??= {})[bookId] ??= { player_id: me, book_id: bookId, how: 'manual', read_at: new Date().toISOString() };
    else delete reads.by[me]?.[bookId];
  }
  return null;
}
