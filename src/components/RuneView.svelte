<script lang="ts">
  // One runic text: screenshot, confidence, translation (blurred until its place is
  // explored on my map), map position, notes. Used by the Rosetta tab and the peek window.
  import { t, type Key } from '../lib/i18n.svelte';
  import { lt } from '../lib/loc';
  import { signedUrl } from '../lib/images';
  import { CONF_COLOR } from '../lib/runeMeta';
  import { runeHidden, shown } from '../lib/spoilers.svelte';
  import type { Glyph } from '../lib/types';
  import StorageImage from './StorageImage.svelte';
  import Markdown from './Markdown.svelte';
  import MapLink from './MapLink.svelte';

  let { g, onzoom = null }: { g: Glyph; onzoom?: ((path: string) => void) | null } = $props();
  const hidden = $derived(runeHidden(g));

  // own zoom when the page doesn't provide one
  let zoomUrl = $state<string | null>(null);
  async function zoom() {
    if (!g.image_path) return;
    if (onzoom) onzoom(g.image_path);
    else zoomUrl = await signedUrl(g.image_path);
  }
  function portal(node: HTMLElement) {
    document.body.appendChild(node);
    return { destroy: () => node.remove() };
  }
</script>

<button class="viewpic" onclick={zoom} title={t('ros.fullscreen')}>
  {#if g.image_path}<StorageImage path={g.image_path} pixel class="big" />
  {:else}<span class="sym">{g.symbol}</span>{/if}
</button>
<span class="badge" style:color={CONF_COLOR[g.confidence]}>{t(`conf.${g.confidence}` as Key)}</span>
<h3 class="trtitle">{t('ros.translation')}</h3>
{#if hidden}
  <div class="veil">
    <p>🙈 {t('spoil.rune')}</p>
    <button class="small" onclick={() => shown.add(g.id)}>{t('read.showAnyway')}</button>
  </div>
{/if}
<div class:blurred={hidden} aria-hidden={hidden}>
  {#if g.meaning}<p class="translation">{lt(g, 'meaning')}</p>{:else}<p class="muted">?</p>{/if}
</div>
<div class="row"><MapLink x={g.loc_x} y={g.loc_y} rune={g.id} /></div>
{#if g.notes.trim()}
  <div class="divider"></div>
  <div class:blurred={hidden} aria-hidden={hidden}><Markdown source={lt(g, 'notes')} /></div>
{/if}

{#if zoomUrl}
  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions -->
  <div class="lightbox" use:portal onclick={() => (zoomUrl = null)}><img src={zoomUrl} alt="" /></div>
{/if}

<style>
  .viewpic {
    display: grid; place-items: center; width: 100%; padding: 0.8rem; margin: 0.8rem 0; cursor: zoom-in;
    background: radial-gradient(circle, #241a2e, #07050b); border-image-source: var(--px-stone); box-shadow: inset 0 4px 0 rgba(0, 0, 0, 0.5);
  }
  .viewpic:active { transform: none; }
  .viewpic :global(img.big) { max-width: 100%; max-height: 260px; min-width: 120px; image-rendering: pixelated; }
  .sym { font-size: 5rem; color: var(--gold-bright); }
  .trtitle { margin: 0.9rem 0 0.3rem; color: var(--gold); font-size: 0.95rem; }
  .translation { margin: 0 0 0.6rem; font-size: 1.15rem; white-space: pre-wrap; color: #fff3d6; }
  .veil { color: var(--text-dim); font-style: italic; margin: 0.2rem 0 0.5rem; }
  .veil p { margin: 0 0 0.4rem; }
  .blurred { filter: blur(7px); user-select: none; pointer-events: none; }
  .small { font-size: 0.85rem; }
  .lightbox {
    position: fixed; inset: 0; z-index: 100; background: rgba(0, 0, 0, 0.85);
    display: grid; place-items: center; cursor: zoom-out; padding: 2rem;
  }
  .lightbox img { max-width: 100%; max-height: 100%; image-rendering: pixelated; }
</style>
