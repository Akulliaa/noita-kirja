import type { Book } from './types';

/**
 * Multi-volume books: "Emerald Tablet volume 1", "Emerald Tablet, Vol. IV", "Table d'émeraude tome 15"…
 * Books whose (original) title has the same base name and a volume number are bound together
 * into one series; volumes nobody found yet become blank pages.
 */

const ROMAN: Record<string, number> = { i: 1, v: 5, x: 10, l: 50, c: 100, d: 500, m: 1000 };
function roman(s: string): number {
  let n = 0;
  for (let i = 0; i < s.length; i++) {
    const a = ROMAN[s[i]], b = ROMAN[s[i + 1]] ?? 0;
    n += a < b ? -a : a;
  }
  return n;
}

// "<base> [,:-] volume|vol.|tome|t.|book|livre|part|partie|# <number>" at the end of the title
const VOL = /^(.*?)[\s,.:;\-–—(]*\b(?:volumes?|vol\.?|tomes?|t\.|book|livre|part|partie|chapitre|chapter|no\.?|n°)\s*(\d+|[ivxlcdm]+)\)?\s*$|^(.*?)[\s,.:;\-–—]*#\s*(\d+)\s*$/i;

export interface VolumeInfo { base: string; key: string; volume: number }

export function parseVolume(title: string): VolumeInfo | null {
  const m = title.trim().match(VOL);
  if (!m) return null;
  const base = (m[1] ?? m[3] ?? '').trim();
  const raw = (m[2] ?? m[4] ?? '').toLowerCase();
  const volume = /^\d+$/.test(raw) ? parseInt(raw, 10) : roman(raw);
  if (!base || !volume || volume > 500) return null;
  const key = base.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
  return key ? { base, key, volume } : null;
}

export interface Series {
  key: string;
  /** pages[i] is volume i+1; null when that volume hasn't been found yet */
  pages: (Book | null)[];
}

/** All series with at least two found volumes, or one volume above 1 (so the gaps show). */
export function buildSeries(books: Book[]): Map<string, Series> {
  const groups = new Map<string, Map<number, Book>>();
  for (const b of [...books].sort((a, z) => a.created_at.localeCompare(z.created_at))) {
    const v = parseVolume(b.title);
    if (!v) continue;
    const g = groups.get(v.key) ?? new Map<number, Book>();
    if (!g.has(v.volume)) g.set(v.volume, b); // duplicate volume: the first one found wins
    groups.set(v.key, g);
  }
  const out = new Map<string, Series>();
  for (const [key, g] of groups) {
    const max = Math.max(...g.keys());
    if (g.size < 2 && max === 1) continue;
    out.set(key, { key, pages: Array.from({ length: max }, (_, i) => g.get(i + 1) ?? null) });
  }
  return out;
}

/** The series a book belongs to (if it's one of its bound volumes) and its volume number. */
export function seriesOf(book: Book, all: Map<string, Series>): { series: Series; volume: number } | null {
  const v = parseVolume(book.title);
  if (!v) return null;
  const s = all.get(v.key);
  if (!s || s.pages[v.volume - 1]?.id !== book.id) return null;
  return { series: s, volume: v.volume };
}
