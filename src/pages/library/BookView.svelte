<script lang="ts">
  import { supabase } from '../../lib/supabase';
  import { books, notes } from '../../lib/stores';
  import { personName } from '../../lib/live.svelte';
  import { isAdmin } from '../../lib/auth.svelte';
  import { go } from '../../lib/router.svelte';
  import { t, i18n, type Key } from '../../lib/i18n.svelte';
  import Markdown from '../../components/Markdown.svelte';
  import MapLink from '../../components/MapLink.svelte';
  import { lt, untranslated } from '../../lib/loc';
  import { onMount } from 'svelte';
  import { sfx } from '../../lib/sound.svelte';
  import { buildSeries, seriesOf } from '../../lib/series';
  import { myRead, spotExplored, setRead } from '../../lib/reads.svelte';
  import { fog } from '../../lib/fogStore.svelte';
  import { prefs, setLibraryPrefs } from '../../lib/prefs.svelte';
  import { startSpoilers, bookHidden, shown } from '../../lib/spoilers.svelte';
  import { peek } from '../../lib/peek.svelte';
  let showOriginal = $state(false);
  const f = (field: string) => (book ? (showOriginal ? (book as any)[field] ?? '' : lt(book, field)) : '');

  // embedded = shown in a peek window: no "back" link, other volumes open in the window (onopen)
  let { id, embedded = false, onopen = null }: { id: string; embedded?: boolean; onopen?: ((id: string) => void) | null } = $props();
  const book = $derived(books.get(id));
  startSpoilers(); notes.start();
  // notes pointing to this book (migration 016)
  const aboutNotes = $derived(notes.state.items.filter((n) => n.book_ids?.includes(id)));

  // ---- Read in the game? ----
  const mine = $derived(myRead(id));
  let explored = $state<boolean | null>(null); // is the book's spot explored on my map?
  $effect(() => {
    const b = book;
    fog.version; // check again when my map changes
    explored = null;
    if (!b || mine) return;
    let alive = true;
    // if the check fails (offline...), let the server decide
    spotExplored(b).then((v) => { if (alive) explored = v; }, () => { if (alive) explored = true; });
    return () => { alive = false; };
  });
  const why = $derived(!book || mine ? '' : book.loc_x === null ? t('read.noPlace') : explored === false ? t('read.needExplore') : '');
  let busy = $state(false);
  let readErr = $state('');
  const ERR: Record<string, Key> = { 'place not explored yet': 'read.needExplore', 'book without a map position': 'read.noPlace' };
  async function toggleRead(read: boolean) {
    busy = true; readErr = '';
    const e = await setRead(id, read);
    busy = false;
    if (e) readErr = ERR[e] ? t(ERR[e]) : e;
    else if (read) sfx('stamp');
  }
  // the text stays blurred until read / its spot is explored on my map, or "show anyway"
  const blurred = $derived(!!book && bookHidden(book));

  // Two-page spread: text on the left page, screenshots as illustrations on the right.
  const IMG = /!\[[^\]]*\]\([^)]*\)/g;
  const content = $derived(f('content'));
  const pictures = $derived(content.match(IMG) ?? []);
  const text = $derived(content.replace(IMG, '').replace(/\n{3,}/g, '\n\n').trim());

  onMount(() => sfx('page'));

  // Multi-volume series: volumes bound together, missing ones are black pages.
  const series = $derived(book ? seriesOf(book, buildSeries(books.state.items)) : null);
  let blank = $state<number | null>(null); // missing volume currently shown
  const vol = $derived(blank ?? series?.volume ?? 0);
  function openVolume(n: number) {
    if (!series || n < 1 || n > series.series.pages.length || n === vol) return;
    const page = series.series.pages[n - 1];
    sfx('page');
    if (!page) blank = n;
    else if (page.id === id) blank = null;
    else if (onopen) onopen(page.id);
    else go(`/library/${page.id}`);
  }
  function onKey(e: KeyboardEvent) {
    if (!series || (e.target as HTMLElement)?.closest?.('input, textarea, select, [contenteditable]')) return;
    if (!embedded && peek.stack.length) return; // a window is open above this page: the keys are its
    if (e.key === 'ArrowLeft') openVolume(vol - 1);
    else if (e.key === 'ArrowRight') openVolume(vol + 1);
  }

  async function remove() {
    if (!book || !confirm(t('notes.deleteConfirm', { title: book.title }))) return;
    const { error } = await supabase.from('books').delete().eq('id', id);
    if (error) return alert(error.message);
    go('/library');
  }
  const fmt = (s: string) => new Date(s).toLocaleDateString(i18n.lang === 'fr' ? 'fr-FR' : 'en-GB');
</script>

<svelte:window onkeydown={onKey} />
{#if !embedded}<a class="back" href="#/library">← {t('nav.library')}</a>{/if}

{#if !books.state.loaded}
  <p class="muted">{t('common.loading')}</p>
{:else if !book}
  <div class="card muted">{t('notes.notFound')}</div>
{:else}
  {#if series}
    {@const pages = series.series.pages}
    <nav class="volumes">
      <button class="turn" disabled={vol <= 1} onclick={() => openVolume(vol - 1)} title={t('lib.prevVol')}>◀</button>
      <div class="ribbon">
        {#each pages as p, i}
          <button class="vol" class:cur={i + 1 === vol} class:missing={!p} class:read={!!p && !!myRead(p.id)} onclick={() => openVolume(i + 1)}
            title={p ? lt(p, 'title') + (myRead(p.id) ? ` · ✓ ${t('read.badge')}` : '') : t('lib.missingVol', { n: i + 1 })}>{i + 1}</button>
        {/each}
      </div>
      <button class="turn" disabled={vol >= pages.length} onclick={() => openVolume(vol + 1)} title={t('lib.nextVol')}>▶</button>
    </nav>
  {/if}
  {#if blank !== null}
    {#key blank}
      <div class="blankpage">
        <span class="bvol">{t('lib.volume', { n: blank })}</span>
        <p>{t('lib.missingVol', { n: blank })}</p>
      </div>
    {/key}
  {:else}
  <div class="book" class:spread={pictures.length > 0}>
  <article class="parchment page left">
    <h1>{f('title')}</h1>
    <div class="row meta">
      <MapLink x={book.loc_x} y={book.loc_y} label={f('loc_label')} book={book.id} />
      {#each book.tags as tg}<span class="tag">#{tg}</span>{/each}
      <span class="spacer"></span>
      <span class="who">{t('lib.foundBy', { name: personName(book.found_by) })} · {fmt(book.created_at)}</span>
    </div>
    <div class="row readrow">
      {#if mine}
        <span class="readok">✓ {t('read.on', { date: fmt(mine.read_at) })}{#if mine.how !== 'manual'} · {t(mine.how === 'auto' ? 'read.how.auto' : 'read.how.found')}{/if}</span>
        <button class="small ghost" disabled={busy} onclick={() => toggleRead(false)} title={t('read.unmark')}>✕</button>
      {:else}
        <button class="small" disabled={busy || !!why || explored === null} onclick={() => toggleRead(true)} title={why}>📖 {t('read.mark')}</button>
        {#if why}<span class="whynot">{why}</span>{/if}
      {/if}
      <span class="spacer"></span>
      <label class="check blurpref"><input type="checkbox" checked={prefs.value.library.blurUnread}
        onchange={(e) => setLibraryPrefs({ blurUnread: e.currentTarget.checked })} /> 🙈 {t('read.blurOption')}</label>
    </div>
    {#if readErr}<p class="error small">{readErr}</p>{/if}
    {#if isAdmin()}
      <div class="row actions">
        <a class="btn small" href={`#/library/${book.id}/edit`}>✏️ {t('alc.edit')}</a>
        <button class="small danger" onclick={remove}>🗑 {t('admin.delete')}</button>
      </div>
    {/if}
    <div class="sep"></div>
    {#if blurred}
      <div class="veil">
        <p>🙈 {t('read.blurred')}</p>
        <button class="small" onclick={() => shown.add(id)}>{t('read.showAnyway')}</button>
      </div>
    {/if}
    <div class="text" class:blurred>
      {#if book.lang !== i18n.lang}
        <p class="trline">
          {#if untranslated(book, 'content')}⏳ {t('tr.pending')}{:else}🌐 {t('tr.auto', { lang: book.lang.toUpperCase() })}{/if}
          <button class="small" onclick={() => (showOriginal = !showOriginal)}>{showOriginal ? t('tr.showTranslation') : t('tr.showOriginal')}</button>
        </p>
      {/if}
      {#if text}<Markdown source={text} />{:else if !pictures.length}<p>{t('md.empty')}</p>{/if}
    </div>
    {#if aboutNotes.length}
      <div class="sep"></div>
      <div class="about">
        <span class="lbl">📜 {t('lib.aboutNotes')}</span>
        {#each aboutNotes as n (n.id)}<a class="notechip" href={`#/notes/${n.id}`}>{lt(n, 'title')}</a>{/each}
      </div>
    {/if}
  </article>
  {#if pictures.length}
    <aside class="parchment page right">
      <div class="illus" class:blurred><Markdown source={pictures.join('\n\n')} /></div>
    </aside>
  {/if}
  </div>
  {/if}
{/if}

<style>
  .back { display: inline-block; margin-bottom: 0.8rem; text-decoration: none; }
  .page { max-width: 900px; margin: 0 auto; padding: 2rem 2.4rem; }
  .book { perspective: 2200px; }
  .book.spread { display: grid; grid-template-columns: 1fr 1fr; max-width: 1280px; margin: 0 auto; }
  .book.spread .page { max-width: none; margin: 0; }
  /* the fold in the middle */
  .book.spread .left { box-shadow: var(--shadow), inset -28px 0 30px -18px rgba(70, 40, 10, 0.55), inset 0 0 50px rgba(110, 70, 20, 0.3); }
  .book.spread .right {
    box-shadow: var(--shadow), inset 28px 0 30px -18px rgba(70, 40, 10, 0.55), inset 0 0 50px rgba(110, 70, 20, 0.3);
    transform-origin: left center;
    animation: turn 0.75s cubic-bezier(0.3, 0.6, 0.3, 1) both;
  }
  @keyframes turn {
    from { transform: rotateY(-110deg); filter: brightness(0.7); }
    to { transform: none; filter: none; }
  }
  .illus { display: grid; gap: 1rem; align-content: start; }
  .illus :global(img) {
    display: block; margin: 0 auto; max-height: 70vh; width: auto;
    border: 3px solid #5a4128; box-shadow: 0 3px 8px rgba(60, 35, 10, 0.45); transform: rotate(-0.6deg);
  }
  .illus :global(p:nth-child(even) img) { transform: rotate(0.8deg); }
  @media (max-width: 900px) {
    .book.spread { grid-template-columns: 1fr; gap: 1rem; }
    .book.spread .right { animation: none; }
  }
  .volumes { display: flex; align-items: center; justify-content: center; gap: 0.5rem; margin: 0 auto 1rem; max-width: 1280px; }
  .ribbon { display: flex; flex-wrap: wrap; justify-content: center; gap: 0.3rem; }
  .vol { min-width: 2.1rem; padding: 0.2rem 0.45rem; font-size: 0.85rem; background: var(--parchment-2, #d9c49a); color: var(--ink); border: 1px solid var(--gold-dim); }
  .vol.missing { background: #111; color: #666; border-color: #333; }
  .vol.cur { outline: 2px solid var(--gold-bright); transform: translateY(-2px); font-weight: bold; }
  .vol.read { box-shadow: inset 0 -3px 0 #5e8f3a; }
  .readrow { gap: 0.5rem; margin-top: 0.6rem; font-size: 0.9rem; }
  .readok { color: #3f6b22; font-weight: 600; }
  .whynot { color: var(--ink-soft); font-style: italic; font-size: 0.85rem; }
  .blurpref { display: inline-flex; align-items: center; gap: 0.35rem; color: var(--ink-soft); font-size: 0.85rem; cursor: pointer; }
  .blurpref input { width: auto; }
  .blurred { filter: blur(7px); user-select: none; pointer-events: none; }
  .veil { text-align: center; color: var(--ink-soft); font-style: italic; margin-bottom: 0.8rem; }
  .veil p { margin: 0 0 0.4rem; }
  .turn { font-size: 1.1rem; padding: 0.3rem 0.8rem; }
  .blankpage {
    max-width: 900px; min-height: 60vh; margin: 0 auto; display: flex; flex-direction: column; align-items: center; justify-content: center;
    background: radial-gradient(ellipse at center, #141210, #050403 75%); border: 1px solid #2a2218; box-shadow: var(--shadow), inset 0 0 60px #000;
    color: #5d5345; text-align: center; transform-origin: left center; animation: turn 0.6s cubic-bezier(0.3, 0.6, 0.3, 1) both;
  }
  .bvol { font-size: 1.6rem; letter-spacing: 0.2em; text-transform: uppercase; color: #6e604c; }
  .blankpage p { font-style: italic; }
  .page h1 { color: var(--ink); text-align: center; }
  .meta { gap: 0.45rem; }
  .tag { font-size: 0.85rem; color: #2f5a7a; }
  .who { font-size: 0.85rem; color: var(--ink-soft); }
  .actions { margin-top: 0.6rem; }
  .small { font-size: 0.85rem; }
  .trline { font-size: 0.85rem; color: var(--ink-soft); }
  .sep { height: 2px; margin: 1.2rem 0; background: linear-gradient(90deg, transparent, var(--parchment-3), transparent); }
  .text { font-size: 1.08rem; }
  .text :global(.md) { color: var(--ink); }
  .page :global(.maplink) { background: #2f5a7a; color: #fff; border-color: #2f5a7a; }
  .about { display: flex; flex-wrap: wrap; align-items: center; gap: 0.4rem; font-size: 0.92rem; }
  .about .lbl { color: var(--ink-soft); margin-right: 0.2rem; }
  .notechip { padding: 0.1rem 0.55rem; border: 1px solid var(--parchment-3, #b89a66); color: #5a2e1a; text-decoration: none; background: rgba(255, 255, 255, 0.25); }
  .notechip:hover { border-color: #5a2e1a; }
</style>
