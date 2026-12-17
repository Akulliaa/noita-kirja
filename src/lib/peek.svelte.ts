// "Peek" windows: what a page opens from another tab (a place on the map, a quest's route,
// a book, a note, a runic text) shows in a window above the current page instead of
// leaving it. Windows stack (← back), Esc / ✕ / a click outside closes them, and
// "open in its tab" goes to the full page.
//
// Works on plain links: a click on <a href="#/library/…"> etc. is caught (capture phase)
// when it points to another tab than the current one, or comes from inside a window.
// Links that edit (#/map?place=…, …/edit, …/new) keep navigating normally.
import { route } from './router.svelte';

export type PeekTarget =
  | { kind: 'map'; query: string }              // what follows "#/map?"
  | { kind: 'note'; id: string; step?: number }
  | { kind: 'book'; id: string }
  | { kind: 'rune'; id: string };
export type PeekEntry = PeekTarget & { key: number };

export const peek = $state<{ stack: PeekEntry[] }>({ stack: [] });
let nextKey = 1;

const SECTION: Record<PeekTarget['kind'], string> = { map: 'map', note: 'notes', book: 'library', rune: 'rosetta' };

/** The window target of an in-app link, or null when it must navigate normally. */
export function targetOf(href: string | null): PeekTarget | null {
  if (!href?.startsWith('#/')) return null;
  const [path, qs = ''] = href.slice(1).split('?');
  const parts = path.split('/').filter(Boolean);
  const q = new URLSearchParams(qs);
  switch (parts[0]) {
    case 'map':
      if (parts.length > 1 || q.has('place') || q.has('placeRune')) return null;
      if (!(q.has('x') && q.has('y')) && !['quest', 'book', 'rune', 'player'].some((k) => q.has(k))) return null;
      return { kind: 'map', query: qs };
    case 'notes':
      if (parts.length !== 2 || parts[1] === 'new') return null;
      return { kind: 'note', id: parts[1], step: Number(q.get('step')) || undefined };
    case 'library':
      if (parts.length !== 2 || parts[1] === 'new') return null;
      return { kind: 'book', id: parts[1] };
    case 'rosetta':
      return q.get('g') ? { kind: 'rune', id: q.get('g')! } : null;
  }
  return null;
}

/** Link to the full page of a target. */
export function hrefOf(t: PeekTarget): string {
  switch (t.kind) {
    case 'map': return t.query ? `#/map?${t.query}` : '#/map';
    case 'note': return `#/notes/${t.id}${t.step ? `?step=${t.step}` : ''}`;
    case 'book': return `#/library/${t.id}`;
    case 'rune': return `#/rosetta?g=${t.id}`;
  }
}

const same = (a: PeekTarget, b: PeekTarget) =>
  a.kind === b.kind && (a.kind === 'map' || (a as { id: string }).id === (b as { id: string }).id);

/** Open a window: on top of the others (from a window), or alone (from the page). */
export function openPeek(t: PeekTarget, stacked = false) {
  const entry = { ...t, key: nextKey++ } as PeekEntry;
  const top = peek.stack[peek.stack.length - 1];
  if (!stacked) peek.stack = [entry];
  else if (top && same(top, t)) peek.stack = [...peek.stack.slice(0, -1), entry]; // map → map, same note: replace
  else peek.stack = [...peek.stack, entry];
}

export const backPeek = () => { peek.stack = peek.stack.slice(0, -1); };
export const closePeek = () => { if (peek.stack.length) peek.stack = []; };

/** Replace the top window's target in place (same key unless `remount`). */
export function setTop(t: PeekTarget, remount = false) {
  const top = peek.stack[peek.stack.length - 1];
  if (!top) return;
  peek.stack = [...peek.stack.slice(0, -1), { ...t, key: remount ? nextKey++ : top.key } as PeekEntry];
}

let installed = false;
/** Catch in-app links (call once, from the layout). */
export function installPeek() {
  if (installed) return;
  installed = true;
  window.addEventListener('click', (e) => {
    if (e.defaultPrevented || e.button !== 0 || e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) return;
    const a = (e.target as Element | null)?.closest?.('a[href^="#/"]') as HTMLAnchorElement | null;
    if (!a || a.target || a.closest('[data-nopeek]')) return;
    const t = targetOf(a.getAttribute('href'));
    if (!t) return;
    const inWindow = !!a.closest('.peek-window');
    if (!inWindow && SECTION[t.kind] === (route.parts[0] ?? '')) return; // same tab: navigate as usual
    e.preventDefault();
    openPeek(t, inWindow);
  }, true);
  // any real navigation closes the windows
  window.addEventListener('hashchange', closePeek);
  window.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || !peek.stack.length) return;
    if (document.querySelector('.lightbox')) return; // a zoomed picture closes first (on click)
    e.stopPropagation();
    backPeek();
  }, true);
}
