<script lang="ts">
  // Window above the current page for what a tab opens from another one (see peek.svelte.ts).
  import { peek, backPeek, closePeek, setTop, hrefOf, type PeekEntry } from '../lib/peek.svelte';
  import { notes, books, glyphs } from '../lib/stores';
  import { t } from '../lib/i18n.svelte';
  import { lt } from '../lib/loc';
  import MapPage from '../pages/Map.svelte';
  import NoteView from '../pages/notes/NoteView.svelte';
  import BookView from '../pages/library/BookView.svelte';
  import RuneView from './RuneView.svelte';

  notes.start(); books.start(); glyphs.start();

  const top = $derived<PeekEntry | undefined>(peek.stack[peek.stack.length - 1]);
  const ICON = { map: '🗺️', note: '📜', book: '📖', rune: '🔣' } as const;
  const title = $derived.by(() => {
    const e = top;
    if (!e) return '';
    if (e.kind === 'map') return t('nav.map');
    if (e.kind === 'note') return lt(notes.get(e.id), 'title') || t('nav.notes');
    if (e.kind === 'book') return lt(books.get(e.id), 'title') || t('nav.library');
    return t('ros.text');
  });
  const playerOf = (q: string) => new URLSearchParams(q).get('player') ?? '';

  // the page under the window doesn't scroll while it is open
  $effect(() => {
    if (!top) return;
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = prev; };
  });

  // closes on a click outside, but not at the end of a drag that started inside (panning the map)
  let downOutside = false;
</script>

{#if top}
  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions -->
  <div class="peek-bg"
    onpointerdown={(e) => (downOutside = e.target === e.currentTarget)}
    onclick={(e) => { if (downOutside && e.target === e.currentTarget) closePeek(); downOutside = false; }}>
    <div class="peek-window" class:wide={top.kind === 'map'} role="dialog" aria-modal="true" aria-label={title}>
      <header>
        {#if peek.stack.length > 1}
          <button class="small ghost" onclick={backPeek} title={t('peek.back')} aria-label={t('peek.back')}>←</button>
        {/if}
        <span class="ttl">{ICON[top.kind]} {title}</span>
        <span class="spacer"></span>
        <a class="btn small" href={hrefOf(top)} data-nopeek>↗ {t('peek.openTab')}</a>
        <button class="small" onclick={closePeek} title={t('common.close')} aria-label={t('common.close')}>✕</button>
      </header>
      <div class="body" class:map={top.kind === 'map'}>
        {#key top.key}
          {#if top.kind === 'map'}
            {@const e = top}
            {#key playerOf(e.query)}
              <!-- the map's own links (other player, close the quest focus) change this window -->
              <MapPage query={e.query} onquery={(q) => setTop({ kind: 'map', query: q }, playerOf(q) !== playerOf(e.query))} />
            {/key}
          {:else if top.kind === 'note'}
            <NoteView id={top.id} step={top.step ?? null} embedded />
          {:else if top.kind === 'book'}
            <BookView id={top.id} embedded onopen={(id) => setTop({ kind: 'book', id }, true)} />
          {:else}
            {@const g = glyphs.get(top.id)}
            <div class="card runecard">
              {#if g}<RuneView {g} />{:else if glyphs.state.loaded}<p class="muted">{t('notes.notFound')}</p>{:else}<p class="muted">{t('common.loading')}</p>{/if}
            </div>
          {/if}
        {/key}
      </div>
    </div>
  </div>
{/if}

<style>
  .peek-bg {
    position: fixed; inset: 0; z-index: 50; display: grid; place-items: center;
    background: rgba(5, 3, 8, 0.72); backdrop-filter: blur(2px);
    animation: fade 0.15s ease-out;
  }
  .peek-window {
    display: flex; flex-direction: column; width: min(980px, 94vw); max-height: 90vh;
    background-color: var(--cave-0, #0d0912); border: 2px solid transparent; border-image: var(--px-gold) 3 / 6px stretch;
    background-clip: padding-box; box-shadow: 0 20px 60px rgba(0, 0, 0, 0.7);
    animation: rise 0.18s ease-out;
  }
  .peek-window.wide { width: 94vw; height: 90vh; }
  header {
    display: flex; align-items: center; gap: 0.5rem; padding: 0.45rem 0.7rem;
    background: linear-gradient(180deg, var(--stone-2, #2a2030), var(--stone-1, #1d1622));
    border-bottom: 1px solid rgba(212, 175, 85, 0.3);
  }
  .ttl {
    font-family: var(--font-title); color: var(--gold-bright); font-size: 1.05rem;
    overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0;
  }
  .small { font-size: 0.85rem; }
  .body { flex: 1; min-height: 0; overflow: auto; padding: 1rem clamp(0.6rem, 2vw, 1.4rem); }
  .body.map { padding: 0; overflow: hidden; }
  .runecard { max-width: 520px; margin: 0 auto; }
  @keyframes fade { from { opacity: 0; } }
  @keyframes rise { from { opacity: 0; transform: translateY(12px) scale(0.98); } }
  @media (prefers-reduced-motion: reduce) { .peek-bg, .peek-window { animation: none; } }
  @media (max-width: 820px) {
    .peek-window, .peek-window.wide { width: 100vw; height: 100dvh; max-height: none; }
  }
</style>
