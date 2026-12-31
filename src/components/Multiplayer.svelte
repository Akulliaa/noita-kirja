<script lang="ts">
  // Download of the "Noita Multiplayer" setup and how to play with it.
  // The setup and lib/multiplayer.json are made by multiplayer/build.sh. No spoilers here either.
  import { onMount } from 'svelte';
  import { route } from '../lib/router.svelte';
  import { t } from '../lib/i18n.svelte';
  import setup from '../lib/multiplayer.json';

  const file = 'noita-multiplayer-setup.exe';
  const url = `${import.meta.env.BASE_URL}downloads/${file}`;
  const icon = `${import.meta.env.BASE_URL}noita-multiplayer.svg`;
  const size = Math.round(setup.bytes / 1e6);

  // the link #/tracker?multiplayer opens the page at this part
  let part: HTMLElement;
  onMount(() => { if (route.query.has('multiplayer')) part.scrollIntoView(); });
</script>

<div class="divider"></div>

<section id="multiplayer" bind:this={part}>
  <h2 class="title"><img src={icon} alt="" width="40" height="40" /> {t('mp.title')}</h2>
  <p class="muted">{t('mp.intro')}</p>

  <section class="card">
    <h2>1. {t('mp.install')}</h2>
    <a class="btn primary" href={url} download={file}>⬇ {t('mp.download')}</a>
    <p class="muted small">{t('mp.version', { version: setup.version, build: setup.build, size })}</p>
    <p class="small notice">👥 {t('mp.same')}</p>
    <ol>
      <li>{t('mp.install1')} <code>{file}</code></li>
      <li>{t('mp.install2')}</li>
      <li>{t('mp.install3')}</li>
    </ol>
    <div class="warn small">
      <p>🛡️ {t('mp.warn')}</p>
      <ul>
        <li><strong>Edge</strong> — {t('mp.warnEdge')}</li>
        <li><strong>Chrome</strong> — {t('mp.warnChrome')}</li>
        <li><strong>Windows</strong> — {t('mp.warnWindows')}</li>
      </ul>
    </div>
  </section>

  <section class="card">
    <h2>2. {t('mp.play')}</h2>
    <ol>
      <li>{t('mp.play1')}</li>
      <li>{t('mp.play2')}</li>
      <li>{t('mp.play3')}</li>
      <li>{t('mp.play4')}</li>
    </ol>
  </section>

  <section class="card">
    <h2>❓ {t('trk.help')}</h2>
    <ul>
      <li>{t('mp.help1')}</li>
      <li>{t('mp.help2')}</li>
      <li>{t('mp.help3')}</li>
      <li>{t('mp.help4')}</li>
      <li>{t('mp.help5')} <code>%LOCALAPPDATA%\Programs\Noita Multiplayer</code></li>
      <li>{t('mp.help6')}</li>
    </ul>
    <p class="muted small">
      {t('mp.credit')} <a href="https://github.com/IntQuant/noita_entangled_worlds" target="_blank" rel="noopener">Noita Entangled Worlds</a>
    </p>
  </section>
</section>

<style>
  section { margin-top: 1rem; scroll-margin-top: 1rem; }
  .title { display: flex; align-items: center; gap: 0.6rem; font-size: 1.8rem; color: var(--gold-bright); }
  .title img { image-rendering: pixelated; }
  .small { font-size: 0.88rem; }
  .notice { color: var(--gold-bright); }
  li { margin: 0.35rem 0; }
  code { background: rgba(0, 0, 0, 0.35); padding: 0.1em 0.35em; border-radius: 2px; overflow-wrap: anywhere; }
  .warn { background: rgba(0, 0, 0, 0.25); border-left: 4px solid var(--gold-dim); padding: 0.6rem 0.9rem; }
  .warn p { margin: 0; }
  .warn ul { margin: 0.3rem 0 0; }
</style>
