<script lang="ts">
  // The weekly recap as a short film: the site darkens, letterbox bars slide in, and each
  // award gets its own scene (icon, title, winner, count-up, runners-up). Ends on a hall of fame.
  // Click / → next, ← back, Space pause, Esc close. Pauses by itself while the tab is hidden.
  import { onMount, untrack } from 'svelte';
  import { t, i18n, type Key } from '../lib/i18n.svelte';
  import { people, personName, personColor } from '../lib/live.svelte';
  import { books } from '../lib/stores';
  import { reads } from '../lib/reads.svelte';
  import { weekStart, loadWeek, duration, type WeekData } from '../lib/playStats.svelte';
  import {
    cinema, closeRecap, hasActivity, playerWeeks, ranking, nemesisOf, fmtStat, counted, AWARDS, STATS,
    type Award, type Ranked, type Nemesis, type PlayerWeek, type Stat,
  } from '../lib/weekly.svelte';
  import { sfx } from '../lib/sound.svelte';
  import CountUp from './CountUp.svelte';

  type Slide =
    | { kind: 'intro' }
    | { kind: 'award'; award: Award; winners: Ranked[]; rest: Ranked[] }
    | { kind: 'nemesis'; nem: Nemesis }
    | { kind: 'final' }
    | { kind: 'empty' };

  /** How long each kind of scene stays (ms); 0 = until the viewer moves on. */
  const DUR: Record<Slide['kind'], number> = { intro: 5500, award: 6500, nemesis: 7000, final: 0, empty: 0 };
  const NEMESIS_COLOR = '#ff3b30';

  let offset = $state(0);
  let data = $state<WeekData | null>(null);
  let failed = $state(false);
  let rows = $state<PlayerWeek[]>([]);
  let slides = $state<Slide[]>([]);
  let index = $state(0);
  let paused = $state(false);
  let closing = $state(false);
  let root: HTMLDivElement;

  const from = $derived(weekStart(offset));
  const to = $derived(weekStart(offset + 1));
  const slide = $derived(slides[index] as Slide | undefined);
  const last = $derived(index >= slides.length - 1);
  const accent = $derived(
    !slide || slide.kind === 'intro' || slide.kind === 'empty' ? '#b46cff'
      : slide.kind === 'award' ? slide.award.color
      : slide.kind === 'nemesis' ? NEMESIS_COLOR : '#ffd97a');

  const day = (d: Date) => d.toLocaleDateString(i18n.lang === 'fr' ? 'fr-FR' : 'en-GB', { day: 'numeric', month: 'long' });
  const range = $derived(`${day(from)} – ${day(new Date(to.getTime() - 12 * 3600e3))}`);
  const weekLabel = $derived(offset === 0 ? t('recap.thisWeek') : offset === -1 ? t('recap.lastWeek') : '');

  const total = $derived(Object.fromEntries(STATS.map((s) => [s, rows.reduce((a, r) => a + r[s], 0)])) as Record<Stat, number>);
  const chips = $derived(
    (['played', 'kills', 'gold', 'deaths', 'found', 'read'] as const)
      .filter((s) => total[s] > 0)
      .map((s) => `${AWARDS.find((a) => a.id === s)!.icon} ${fmtStat(s, total[s])}`));

  const initial = (id: string) => personName(id).slice(0, 1).toUpperCase();
  const medal = (rank: number) => (rank === 2 ? '🥈' : rank === 3 ? '🥉' : `${rank}.`);
  const names = (list: { id: string }[]) => list.map((w) => personName(w.id)).join(' & ');

  // Embers drifting up in the color of the scene (random once).
  const SPARKS = Array.from({ length: 34 }, () => ({
    x: Math.random() * 100, delay: -Math.random() * 10, dur: 5 + Math.random() * 6,
    size: Math.random() < 0.75 ? 3 : 5, drift: (Math.random() - 0.5) * 140,
  }));

  function build(list: PlayerWeek[], d: WeekData): Slide[] {
    if (!list.length) return [{ kind: 'empty' }];
    const out: Slide[] = [{ kind: 'intro' }];
    for (const award of AWARDS) {
      const r = ranking(list, award.id);
      if (!r.length) continue;
      out.push({ kind: 'award', award, winners: r.filter((x) => x.rank === 1), rest: r.filter((x) => x.rank > 1).slice(0, 4) });
      if (award.id === 'deaths') {
        const nem = nemesisOf(d, list);
        if (nem) out.push({ kind: 'nemesis', nem });
      }
    }
    out.push({ kind: 'final' });
    return out;
  }

  // ---- timing ---------------------------------------------------------------
  let timer: ReturnType<typeof setTimeout> | null = null;
  let cues: ReturnType<typeof setTimeout>[] = [];
  let left = 0;   // ms still to wait on this scene
  let since = 0;  // when the current wait started

  function stopTimer() { if (timer) clearTimeout(timer); timer = null; }
  function runTimer() {
    stopTimer();
    if (paused || left <= 0) return;
    since = performance.now();
    timer = setTimeout(next, left);
  }

  function show(i: number) {
    index = i;
    left = DUR[slides[i].kind];
    runTimer();
    for (const c of cues) clearTimeout(c);
    cues = [];
    const k = slides[i].kind;
    if (k === 'award' || k === 'nemesis') { sfx('whoosh'); cues.push(setTimeout(() => sfx('stamp'), 1050)); }
    else if (k === 'final') sfx('fanfare');
    else if (k === 'intro') sfx('chime');
  }
  function next() { if (index < slides.length - 1) show(index + 1); }
  function prev() { if (index > 0) show(index - 1); }
  function setPaused(p: boolean) {
    if (p === paused) return;
    if (p && timer) left = Math.max(0, left - (performance.now() - since));
    paused = p;
    if (p) stopTimer(); else runTimer();
  }
  function replay() { paused = false; show(0); }
  function close() {
    if (closing) return;
    closing = true;
    stopTimer();
    setTimeout(closeRecap, 380);
  }

  // Build the scenes once the week and the members / books are loaded.
  $effect(() => {
    if (slides.length || !data || !people.state.loaded || !books.state.loaded || !reads.loaded) return;
    untrack(() => {
      rows = playerWeeks(data!, from, to);
      slides = build(rows, data!);
      show(0);
    });
  });

  function onKey(e: KeyboardEvent) {
    if (e.target instanceof HTMLButtonElement && (e.key === ' ' || e.key === 'Enter')) return; // the button handles it
    if (e.key === 'Escape') close();
    else if (e.key === 'ArrowRight' || e.key === 'PageDown' || e.key === 'Enter') next();
    else if (e.key === 'ArrowLeft' || e.key === 'PageUp') prev();
    else if (e.key === ' ') setPaused(!paused);
    else return;
    e.preventDefault();
  }

  let autoPaused = false;
  function onVisibility() {
    if (document.hidden) { if (!paused) { autoPaused = true; setPaused(true); } }
    else if (autoPaused) { autoPaused = false; setPaused(false); }
  }

  onMount(() => {
    let alive = true;
    (async () => {
      try {
        let off = cinema.offset ?? 0;
        let d = await loadWeek(weekStart(off), weekStart(off + 1));
        if (cinema.offset == null && !hasActivity(d)) {
          // nothing yet this week (e.g. on Monday morning): show last week instead
          const before = await loadWeek(weekStart(-1), weekStart(0));
          if (hasActivity(before)) { off = -1; d = before; }
        }
        if (alive) { offset = off; data = d; }
      } catch {
        if (alive) failed = true;
      }
    })();
    const overflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    const focused = document.activeElement as HTMLElement | null;
    root.focus();
    addEventListener('keydown', onKey);
    document.addEventListener('visibilitychange', onVisibility);
    return () => {
      alive = false;
      stopTimer();
      for (const c of cues) clearTimeout(c);
      document.body.style.overflow = overflow;
      removeEventListener('keydown', onKey);
      document.removeEventListener('visibilitychange', onVisibility);
      focused?.focus?.();
    };
  });
</script>

<div class="cine" class:closing class:paused role="dialog" aria-modal="true" aria-label={t('cine.aria')}
  tabindex="-1" bind:this={root} style:--accent={accent}>
  <div class="glow" aria-hidden="true"></div>
  <div class="sparks" aria-hidden="true">
    {#each SPARKS as p}
      <i style:left="{p.x}%" style:--dl="{p.delay}s" style:--du="{p.dur}s" style:--sz="{p.size}px" style:--dx="{p.drift}px"></i>
    {/each}
  </div>

  <div class="bar top">
    <div class="progress">
      {#each slides as s, i}
        <span class="seg" class:done={i < index}>
          <i class:run={i === index && DUR[s.kind] > 0} class:full={i === index && DUR[s.kind] === 0}
            style:animation-duration="{DUR[s.kind]}ms"></i>
        </span>
      {/each}
    </div>
  </div>

  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions (keys handled on the window) -->
  <div class="stage" class:last onclick={next}>
    {#if failed}
      <div class="slide"><div class="icon">🕯️</div><p class="sub">{t('recap.error')}</p></div>
    {:else if !slide}
      <div class="slide"><div class="loader">✦</div></div>
    {:else}
      {#key index}
        <div class="slide {slide.kind}">
          <div class="flash" aria-hidden="true"></div>

          {#if slide.kind === 'intro'}
            <p class="kicker">✦ {t('cine.presents')} ✦</p>
            <h1 class="big">{t('cine.intro')}</h1>
            <p class="range">{#if weekLabel}{weekLabel} · {/if}{range}</p>
            <p class="sub">{t('cine.introLine', { n: rows.length, s: rows.length > 1 ? 's' : '', time: duration(total.played) })}</p>
            <div class="cast">
              {#each rows as r, i (r.id)}
                <span class="who" style:--c={personColor(r.id)} style:--d="{1700 + i * 140}ms"><span class="av">{initial(r.id)}</span>{personName(r.id)}</span>
              {/each}
            </div>
            <p class="hint">{t('cine.hint')}</p>

          {:else if slide.kind === 'award'}
            {@const a = slide.award}
            <div class="icon">{a.icon}</div>
            <h2 class="title">{t(`cine.cat.${a.id}` as Key)}</h2>
            <p class="sub">{t(`cine.sub.${a.id}` as Key)}</p>
            <div class="winners">
              <div class="rays" aria-hidden="true"></div>
              {#each slide.winners as w (w.id)}
                <span class="who" style:--c={personColor(w.id)}><span class="av">{initial(w.id)}</span>{personName(w.id)}</span>
              {/each}
            </div>
            <div class="value"><CountUp value={slide.winners[0].v} format={(v) => fmtStat(a.id, v)} delay={1300} /></div>
            {#if slide.rest.length}
              <ol class="rest">
                {#each slide.rest as r, i (r.id)}
                  <li style:--c={personColor(r.id)} style:--d="{2300 + i * 170}ms">
                    <span class="medal">{medal(r.rank)}</span><span class="nm">{personName(r.id)}</span><em>{fmtStat(a.id, r.v)}</em>
                  </li>
                {/each}
              </ol>
            {/if}

          {:else if slide.kind === 'nemesis'}
            {@const nem = slide.nem}
            <div class="icon">👹</div>
            <h2 class="title">{t('cine.cat.nemesis')}</h2>
            <p class="sub">{t('cine.sub.nemesis')}</p>
            <div class="winners">
              <div class="rays" aria-hidden="true"></div>
              <span class="enemy">{nem.label}</span>
            </div>
            <div class="value"><CountUp value={nem.n} format={(v) => counted('cine.v.nemesis', v)} delay={1300} /></div>
            <ol class="rest">
              <li class="lbl" style:--d="2200ms">{t('cine.victims')}</li>
              {#each nem.victims as v, i (v.id)}
                <li style:--c={personColor(v.id)} style:--d="{2350 + i * 170}ms"><span class="nm">{personName(v.id)}</span><em>×{v.n}</em></li>
              {/each}
            </ol>

          {:else if slide.kind === 'final'}
            <h1 class="big">🏆 {t('cine.final')}</h1>
            <p class="range">{range}</p>
            <div class="fame">
              {#each slides as s, i}
                {#if s.kind === 'award'}
                  <div class="fcard" style:--a={s.award.color} style:--d="{500 + i * 80}ms">
                    <span class="ficon">{s.award.icon}</span>
                    <span class="ft">{t(`cine.cat.${s.award.id}` as Key)}</span>
                    <strong>
                      {#each s.winners as w, j (w.id)}{#if j}{' & '}{/if}<span style:color={personColor(w.id)}>{personName(w.id)}</span>{/each}
                    </strong>
                    <em>{fmtStat(s.award.id, s.winners[0].v)}</em>
                  </div>
                {:else if s.kind === 'nemesis'}
                  <div class="fcard" style:--a={NEMESIS_COLOR} style:--d="{500 + i * 80}ms">
                    <span class="ficon">👹</span>
                    <span class="ft">{t('cine.cat.nemesis')}</span>
                    <strong class="foe">{s.nem.label}</strong>
                    <em>{counted('cine.v.nemesis', s.nem.n)}</em>
                  </div>
                {/if}
              {/each}
            </div>
            {#if chips.length}
              <p class="together"><span>{t('cine.together')}</span>{#each chips as c}<span class="chip">{c}</span>{/each}</p>
            {/if}
            <div class="actions">
              <button onclick={(e) => { e.stopPropagation(); replay(); }}>↻ {t('cine.replay')}</button>
              <button class="primary" onclick={(e) => { e.stopPropagation(); close(); }}>{t('common.close')}</button>
            </div>

          {:else}
            <div class="icon">🕯️</div>
            <h2 class="title small">{t('cine.empty')}</h2>
            <p class="range">{#if weekLabel}{weekLabel} · {/if}{range}</p>
            <div class="actions">
              <button class="primary" onclick={(e) => { e.stopPropagation(); close(); }}>{t('common.close')}</button>
            </div>
          {/if}
        </div>
      {/key}
    {/if}
  </div>

  <div class="bar bottom">
    <span class="when">🎬 {#if weekLabel}<strong>{weekLabel}</strong><span class="rng"> · {range}</span>{:else}{range}{/if}</span>
    <span class="spacer"></span>
    <button class="ghost" onclick={prev} disabled={index === 0} title={t('cine.prev')} aria-label={t('cine.prev')}>‹</button>
    <button class="ghost" onclick={() => setPaused(!paused)} disabled={!slide || DUR[slide.kind] === 0}
      title={paused ? t('cine.play') : t('cine.pause')} aria-label={paused ? t('cine.play') : t('cine.pause')}>{paused ? '▶' : '⏸'}</button>
    <button class="ghost" onclick={next} disabled={last} title={t('cine.next')} aria-label={t('cine.next')}>›</button>
    <button class="ghost" onclick={close} title={t('common.close')} aria-label={t('common.close')}>✕</button>
  </div>
</div>

<style>
  .cine {
    --accent: #b46cff;
    position: fixed; inset: 0; z-index: 100; display: grid; grid-template-rows: auto 1fr auto;
    background: radial-gradient(ellipse at 50% 45%, rgba(22, 12, 34, 0.8), rgba(2, 1, 5, 0.9) 75%);
    backdrop-filter: blur(3px) saturate(0.4) brightness(0.55);
    overflow: hidden; outline: none; color: var(--text);
    animation: cine-in 0.8s ease-out both;
  }
  .cine.closing { animation: cine-out 0.38s ease-in both; }
  @keyframes cine-in { from { opacity: 0; } }
  @keyframes cine-out { to { opacity: 0; } }
  /* film grain lines + vignette */
  .cine::after {
    content: ''; position: absolute; inset: 0; pointer-events: none; z-index: 3;
    background:
      repeating-linear-gradient(0deg, rgba(255, 255, 255, 0.025) 0 1px, transparent 1px 3px),
      radial-gradient(ellipse at center, transparent 45%, rgba(0, 0, 0, 0.75));
  }

  .glow {
    position: absolute; inset: 0; pointer-events: none;
    background: radial-gradient(circle at 50% 46%, color-mix(in srgb, var(--accent) 26%, transparent), transparent 52%);
    animation: breathe 4.5s ease-in-out infinite;
  }
  @keyframes breathe { 50% { opacity: 0.6; } }

  .sparks { position: absolute; inset: 0; pointer-events: none; overflow: hidden; }
  .sparks i {
    position: absolute; bottom: -12px; width: var(--sz); height: var(--sz);
    background: var(--accent); box-shadow: 0 0 10px var(--accent); opacity: 0;
    animation: spark var(--du) linear var(--dl) infinite;
    transition: background-color 0.8s, box-shadow 0.8s;
  }
  @keyframes spark {
    0% { transform: translate(0, 0); opacity: 0; }
    10% { opacity: 0.9; }
    75% { opacity: 0.5; }
    100% { transform: translate(var(--dx), -105vh); opacity: 0; }
  }

  /* letterbox */
  .bar {
    position: relative; z-index: 4; background: #000;
    display: flex; align-items: center; gap: 0.4rem; padding: 0 clamp(0.8rem, 3vw, 2rem);
  }
  .bar.top { height: clamp(40px, 9vh, 88px); align-items: flex-end; box-shadow: 0 8px 30px #000; animation: bar-top 0.9s cubic-bezier(0.2, 0.8, 0.2, 1) both; }
  .bar.bottom { height: clamp(52px, 10vh, 92px); box-shadow: 0 -8px 30px #000; animation: bar-bottom 0.9s cubic-bezier(0.2, 0.8, 0.2, 1) both; }
  @keyframes bar-top { from { transform: translateY(-100%); } }
  @keyframes bar-bottom { from { transform: translateY(100%); } }
  .when { font-family: var(--font-title); color: var(--text-dim); font-size: 0.95rem; }
  .when strong { color: var(--gold); }
  .bar button { font-size: 1.25rem; padding: 0.15rem 0.7rem 0.25rem; color: #ddd; }

  .progress { display: flex; gap: 5px; width: 100%; margin-bottom: 12px; }
  .seg { flex: 1; height: 4px; background: rgba(255, 255, 255, 0.14); overflow: hidden; }
  .seg i { display: block; width: 100%; height: 100%; background: var(--accent); box-shadow: 0 0 8px var(--accent); transform-origin: left; transform: scaleX(0); }
  .seg.done i, .seg i.full { transform: none; }
  .seg i.run { animation-name: fill; animation-timing-function: linear; animation-fill-mode: both; }
  .paused .seg i.run { animation-play-state: paused; }
  @keyframes fill { to { transform: none; } }

  /* scenes */
  .stage {
    position: relative; z-index: 2; display: grid; place-items: center; min-height: 0; overflow: hidden; cursor: pointer;
    grid-template: minmax(0, 1fr) / minmax(0, 1fr); /* the scene never grows past the screen */
  }
  .stage.last { cursor: default; }
  .slide {
    position: relative; display: flex; flex-direction: column; align-items: center; text-align: center;
    gap: 0.35rem; width: 100%; max-width: 1050px; padding: 1rem;
  }
  .flash { position: fixed; inset: 0; pointer-events: none; background: var(--accent); opacity: 0; animation: flash 0.7s ease-out; }
  @keyframes flash { from { opacity: 0.28; } }
  .loader { font-size: 3rem; color: var(--gold-bright); animation: spin 1.6s linear infinite; }

  .kicker { margin: 0; font-family: var(--font-title); color: var(--magic); letter-spacing: 0.3em; text-transform: uppercase; text-shadow: 0 0 14px var(--magic); animation: fade-up 0.8s 0.2s both; }
  .big {
    margin: 0.2rem 0; font-size: clamp(2.2rem, 6.5vw, 4.8rem); color: var(--gold-bright); line-height: 1.05;
    text-shadow: 0 0 40px rgba(255, 190, 80, 0.6), 4px 4px 0 #000;
    animation: track-in 1.2s 0.45s cubic-bezier(0.2, 0.8, 0.2, 1) both;
  }
  .range { margin: 0; font-family: var(--font-title); font-size: clamp(1.05rem, 2.5vw, 1.5rem); color: #fff; animation: fade-up 0.6s 1s both; }
  .hint { margin-top: 2.2rem; color: var(--text-dim); font-size: 0.85rem; animation: fade-up 0.6s 2.6s both, blink 2.4s 3.2s ease-in-out infinite; }
  @keyframes blink { 50% { opacity: 0.35; } }

  .icon {
    font-size: clamp(3.2rem, 10vh, 5.8rem); line-height: 1;
    filter: drop-shadow(0 0 26px var(--accent)) drop-shadow(4px 4px 0 #000);
    animation: slam 0.8s cubic-bezier(0.2, 1.5, 0.4, 1) both;
  }
  @keyframes slam { from { transform: scale(3) rotate(-12deg); opacity: 0; } 60% { opacity: 1; } }
  .title {
    margin: 0.3rem 0 0; font-size: clamp(1.9rem, 5.5vw, 3.8rem); color: #fff; text-transform: uppercase; letter-spacing: 0.08em;
    text-shadow: 0 0 30px var(--accent), 0 0 60px var(--accent), 4px 4px 0 #000;
    animation: track-in 1s 0.2s cubic-bezier(0.2, 0.8, 0.2, 1) both;
  }
  .title.small { font-size: clamp(1.4rem, 3.6vw, 2.4rem); text-transform: none; }
  @keyframes track-in { from { letter-spacing: 0.6em; opacity: 0; filter: blur(8px); } }
  .sub { margin: 0; color: var(--text-dim); font-size: clamp(1rem, 2.1vw, 1.3rem); font-style: italic; animation: fade-up 0.6s 0.6s both; }
  @keyframes fade-up { from { opacity: 0; transform: translateY(12px); } }

  .winners { position: relative; display: flex; flex-wrap: wrap; justify-content: center; gap: 0.3rem 1.6rem; margin-top: 1.3rem; }
  .rays {
    position: absolute; left: 50%; top: 50%; width: min(110vw, 880px); aspect-ratio: 1; translate: -50% -50%;
    pointer-events: none; z-index: -1;
    background: repeating-conic-gradient(from 0deg, color-mix(in srgb, var(--accent) 20%, transparent) 0deg 6deg, transparent 6deg 18deg);
    -webkit-mask: radial-gradient(circle, #000 4%, transparent 60%);
    mask: radial-gradient(circle, #000 4%, transparent 60%);
    animation: spin 40s linear infinite, fade-in 1.4s 0.9s both;
  }
  @keyframes spin { to { rotate: 360deg; } }
  @keyframes fade-in { from { opacity: 0; } }

  .who {
    display: inline-flex; align-items: center; gap: 0.65rem;
    font-family: var(--font-title); font-weight: 700; font-size: clamp(2.1rem, 6.5vw, 4.4rem); color: var(--c);
    text-shadow: 0 0 28px var(--c), 4px 4px 0 #000;
    animation: reveal 0.9s 1s cubic-bezier(0.2, 1.4, 0.4, 1) both;
  }
  .av {
    width: 1.1em; height: 1.1em; flex: none; display: grid; place-items: center; font-size: 0.6em;
    background: var(--c); color: #111; text-shadow: none;
    box-shadow: 0 0 24px var(--c), inset 0 -4px 0 rgba(0, 0, 0, 0.3);
  }
  @keyframes reveal {
    0% { opacity: 0; transform: scale(0.4); filter: blur(10px) brightness(3); }
    60% { opacity: 1; filter: brightness(1.6); }
    100% { transform: none; filter: none; }
  }
  .enemy {
    font-family: var(--font-title); font-weight: 700; font-size: clamp(2rem, 6vw, 4.2rem); color: #ff7a6b;
    text-shadow: 0 0 30px #ff2a1a, 0 0 60px #ff2a1a, 4px 4px 0 #000;
    animation: reveal 0.9s 1s cubic-bezier(0.2, 1.4, 0.4, 1) both, shake 0.45s 1.8s;
  }
  @keyframes shake { 20%, 60% { translate: -7px 0; } 40%, 80% { translate: 7px 0; } }

  .value {
    margin-top: 0.3rem; font-family: var(--font-title); font-size: clamp(1.4rem, 3.4vw, 2.3rem); color: var(--gold-bright);
    text-shadow: 0 0 18px rgba(255, 190, 80, 0.5), 3px 3px 0 #000; font-variant-numeric: tabular-nums;
    animation: fade-up 0.5s 1.25s both;
  }

  .rest { list-style: none; display: flex; flex-wrap: wrap; justify-content: center; gap: 0.5rem 1.7rem; padding: 0; margin: 1.5rem 0 0; }
  .rest li { display: flex; align-items: baseline; gap: 0.5rem; font-size: clamp(1rem, 2vw, 1.25rem); animation: fade-up 0.5s var(--d) both; }
  .rest .lbl { color: var(--text-dim); font-style: italic; }
  .rest .nm { font-family: var(--font-title); color: var(--c); text-shadow: 0 0 10px var(--c), 2px 2px 0 #000; }
  .rest em { color: var(--text-dim); font-style: normal; }
  .medal { font-size: 1.15em; }

  .cast { display: flex; flex-wrap: wrap; justify-content: center; gap: 0.5rem 1.2rem; margin-top: 1.2rem; }
  .cast .who { font-size: clamp(1.05rem, 2.4vw, 1.5rem); animation: fade-up 0.5s var(--d) both; }

  /* hall of fame: fills the screen between the bars, the cards scroll if they don't fit */
  .slide.final { height: 100%; justify-content: center; padding-block: 0.8rem; }
  .final .big { font-size: clamp(1.6rem, 4vw, 2.8rem); }
  .fame {
    display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 0.6rem; width: 100%;
    margin-top: 0.8rem; padding: 0.3rem; min-height: 0; flex: 0 1 auto; overflow-y: auto;
  }
  .fcard {
    display: grid; justify-items: center; align-content: start; gap: 0.1rem; padding: 0.55rem 0.5rem;
    background: rgba(10, 6, 16, 0.75);
    border: 2px solid color-mix(in srgb, var(--a) 60%, transparent);
    box-shadow: 0 0 18px color-mix(in srgb, var(--a) 28%, transparent), inset 0 0 22px rgba(0, 0, 0, 0.6);
    animation: pop 0.45s var(--d) cubic-bezier(0.2, 1.4, 0.4, 1) both;
  }
  @keyframes pop { from { opacity: 0; transform: translateY(14px) scale(0.85); } }
  .ficon { font-size: 1.45rem; filter: drop-shadow(0 0 10px var(--a)); }
  .ft { font-family: var(--font-title); font-size: 0.78rem; text-transform: uppercase; letter-spacing: 0.1em; color: var(--a); }
  .fcard strong { font-family: var(--font-title); font-size: 1.15rem; text-shadow: 2px 2px 0 #000; }
  .fcard .foe { color: #ff7a6b; }
  .fcard em { color: var(--text-dim); font-style: normal; font-size: 0.9rem; }
  .together { display: flex; flex-wrap: wrap; justify-content: center; align-items: center; gap: 0.4rem 0.7rem; margin: 0.8rem 0 0; animation: fade-up 0.6s 1.6s both; }
  .together > span:first-child { font-family: var(--font-title); color: var(--gold); }
  .chip { padding: 0.12rem 0.6rem; background: rgba(255, 255, 255, 0.06); border: 1px solid rgba(255, 255, 255, 0.12); }
  .actions { display: flex; gap: 0.8rem; justify-content: center; margin-top: 1rem; flex: none; animation: fade-up 0.6s 1.8s both; }

  @media (max-width: 600px) {
    .when .rng { display: none; }
    .fame { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 0.45rem; }
    .fcard strong { font-size: 1rem; }
    .together { font-size: 0.85rem; }
  }
</style>
