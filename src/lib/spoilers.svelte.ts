// No spoilers from the others' discoveries: the text of notes, books and runic texts stays
// blurred until the place it is about is explored on MY map (or I wrote / found it).
// Titles stay readable (to find things); alchemy is never hidden.
//
//  - book: read by me, found / added by me, or its spot explored on my map;
//          a book without a position: only by reading it (as before)
//  - runic text: its spot explored (no position = nothing to check = shown)
//  - note: one of its places explored — places = 📍 map links in the text (quest steps
//          included), pins linked to the note, linked books (a linked book I know counts);
//          no place at all = shown
//  - quest step: its own places; a step without a place follows the previous located step
//  - the map: what others explored and I didn't is blurred; their pins, books, runic texts and
//    quest steps aren't drawn until my map covers their spot
//
// One personal switch (prefs.library.blurUnread, on by default) and a "show anyway" button.
import { SvelteSet } from 'svelte/reactivity';
import { auth } from './auth.svelte';
import { prefs } from './prefs.svelte';
import { fog, grids, startFog } from './fogStore.svelte';
import { CELL, getCell, type FogGrid } from './fog';
import { reads, myRead } from './reads.svelte';
import { books, pins } from './stores';
import { displayQuest, type QuestStep } from './quest';
import type { Book, Glyph, Note, Pin } from './types';

export interface Place { x: number; y: number }

/** Load what the checks need (my map, pins, books). Safe to call often. */
export function startSpoilers() { startFog(); books.start(); pins.start(); }

/** Items I chose to see anyway (this visit only). */
export const shown = new SvelteSet<string>();

/** Is the "hide what I haven't discovered" option on? */
export const hiding = () => prefs.value.library.blurUnread;
const me = () => auth.profile?.id ?? null;

/** Did I explore this spot on my own map? */
export function beenAt(p: Place): boolean {
  void fog.version; // re-check when the map changes (grids itself isn't reactive)
  const id = me();
  const g = id ? grids.get(id) : undefined;
  return !!g && getCell(g, Math.floor(p.x / CELL), Math.floor(p.y / CELL));
}
/** Any of these places explored? (false while my map is still loading) */
const anyBeen = (places: Place[]) => fog.loaded && places.some(beenAt);

/** The area of the map I may see sharp (my explored map), or null when nothing is blurred. */
export function clearArea(): FogGrid | null {
  if (!hiding()) return null;
  void fog.version;
  const id = me();
  return (id && grids.get(id)) || new Map();
}

// ---------------- Points on the map ----------------

/** A point someone else put on the map (pin…): hidden until my map covers its spot. */
export function pointHidden(createdBy: string | null, x: number, y: number): boolean {
  if (!hiding() || (createdBy && createdBy === me())) return false;
  return !anyBeen([{ x, y }]);
}
export const pinHidden = (p: Pin) => pointHidden(p.created_by, p.x, p.y);

// ---------------- Books ----------------

/** Do I know this book? (read it, found / added it, or explored its spot) */
export function bookKnown(b: Book): boolean {
  const id = me();
  if (id && (b.found_by === id || b.created_by === id)) return true;
  if (myRead(b.id)) return true;
  return b.loc_x !== null && b.loc_y !== null && anyBeen([{ x: b.loc_x, y: b.loc_y }]);
}

/** Hide this book's text? */
export function bookHidden(b: Book): boolean {
  if (!hiding() || shown.has(b.id)) return false;
  if (!reads.loaded) return true; // hidden until we know
  return !bookKnown(b);
}

// ---------------- Runic texts ----------------

export function runeHidden(g: Glyph): boolean {
  if (!hiding() || shown.has(g.id) || g.loc_x === null || g.loc_y === null) return false;
  if (g.created_by && g.created_by === me()) return false;
  return !anyBeen([{ x: g.loc_x, y: g.loc_y }]);
}

// ---------------- Notes ----------------

const MAP_LINK = /#\/map\?x=(-?\d+(?:\.\d+)?)&y=(-?\d+(?:\.\d+)?)/g;

/** Places a note is about: map links in its text, pins pointing to it. */
export function notePlaces(n: Note): Place[] {
  const out: Place[] = [];
  for (const m of n.body.matchAll(MAP_LINK)) out.push({ x: Number(m[1]), y: Number(m[2]) });
  for (const p of pins.state.items) if (p.note_id === n.id) out.push({ x: p.x, y: p.y });
  return out;
}

/** The books linked to a note (deleted ones skipped). */
export function linkedBooks(n: Note | null | undefined): Book[] {
  return (n?.book_ids ?? []).map((id) => books.get(id)).filter((b): b is Book => !!b);
}

/** Does the spoiler rule apply to this note at all for me? */
function guarded(n: Note) {
  return hiding() && !shown.has(n.id) && !(n.created_by && n.created_by === me());
}

/** Hide this note's text (everything but the title)? */
export function noteHidden(n: Note): boolean {
  if (!guarded(n)) return false;
  const places = notePlaces(n), linked = linkedBooks(n);
  if (!places.length && !linked.length) return false; // nothing to check against
  if (linked.some(bookKnown) || anyBeen(places)) return false;
  return true;
}

/** For each step of a quest: hidden? (its own places; a step without one follows the previous located step) */
export function stepsHidden(n: Note, steps: QuestStep[]): boolean[] {
  if (!guarded(n)) return steps.map(() => false);
  const whole = noteHidden(n);
  let prev: boolean | null = null;
  return steps.map((s) => {
    const places = s.locs.filter((l): l is { label: string; x: number; y: number } => l.x !== null && l.y !== null);
    if (places.length) prev = !anyBeen(places);
    return prev ?? whole;
  });
}

/**
 * The part of a note's text I may see (for excerpts and search), or null when it is all hidden.
 * `text` is the body in the reader's language.
 */
export function noteVisibleText(n: Note, text: string): string | null {
  if (noteHidden(n)) return null;
  if (n.kind !== 'quest' || !guarded(n)) return text;
  const q = displayQuest(n.body, text);
  if (!q.steps.length) return text;
  const hid = stepsHidden(n, q.steps);
  if (!hid.some(Boolean)) return text;
  return [q.intro, ...q.steps.filter((_, i) => !hid[i]).map((s) => `${s.title}\n${s.body}`)].join('\n\n');
}
