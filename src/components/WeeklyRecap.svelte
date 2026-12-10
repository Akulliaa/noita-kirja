<script lang="ts">
  // Home page: what each player did during one week (Monday → Sunday), with arrows to browse past
  // weeks and the change since the week before; a second tab shows the totals since the beginning.
  import { t, i18n } from '../lib/i18n.svelte';
  import { personName, personColor } from '../lib/live.svelte';
  import { MAP_CELLS } from '../lib/mapMask';
  import { weekStart, loadWeek, duration, percent, type WeekData } from '../lib/playStats.svelte';
  import {
    playerWeeks, zeroWeeks, openRecap, totalsOf, deltaOf, loadAll, trophiesOf, firstDate, ALL_FROM, allTo,
    type PlayerWeek, type Stat,
  } from '../lib/weekly.svelte';

  let mode = $state<'week' | 'all'>('week');
  let offset = $state(0);
  let data = $state<WeekData | null>(null);
  let prevData = $state<WeekData | null>(null);
  let all = $state<WeekData | null>(null);
  let error = $state('');
  const from = $derived(weekStart(offset));
  const to = $derived(weekStart(offset + 1));
  const prevFrom = $derived(weekStart(offset - 1));

  $effect(() => {
    const a = from, b = to, p = prevFrom;
    let alive = true;
    data = null;
    prevData = null;
    Promise.all([loadWeek(a, b), loadWeek(p, a).catch(() => null)])
      .then(([d, pd]) => { if (alive) { data = d; prevData = pd; error = ''; } })
      .catch((e) => { if (alive) error = e?.message ?? String(e); });
    return () => { alive = false; };
  });

  $effect(() => {
    if (mode !== 'all') return;
    let alive = true;
    loadAll()
      .then((d) => { if (alive) { all = d; error = ''; } })
      .catch((e) => { if (alive) error = e?.message ?? String(e); });
    return () => { alive = false; };
  });

  const COLS = ['played', 'runs', 'deaths', 'kills', 'gold', 'ground', 'found', 'read'] as const;
  type Col = (typeof COLS)[number];

  const shown = $derived(mode === 'week' ? data : all);
  const played = $derived(
    mode === 'week' ? (data ? playerWeeks(data, from, to) : [])
      : all ? playerWeeks(all, ALL_FROM, allTo()) : []);
  // nobody played: still list everyone, at zero
  const quiet = $derived(!!shown && !played.length);
  const rows = $derived(quiet ? zeroWeeks() : played);
  const total = $derived(totalsOf(rows));
  const prevTotal = $derived(mode === 'week' && prevData ? totalsOf(playerWeeks(prevData, prevFrom, from)) : null);
  const best = $derived(Object.fromEntries(COLS.map((c) => [c, Math.max(0, ...rows.map((r) => r[c]))])) as Record<Col, number>);
  const top = (r: PlayerWeek, c: Col) => rows.length > 1 && r[c] > 0 && r[c] === best[c];

  // all time: weekly trophies won by each player
  const trophies = $derived(mode === 'all' && all ? trophiesOf(all) : null);
  const nTrophies = (id: string) => trophies?.get(id)?.length ?? 0;
  const bestTrophies = $derived(Math.max(0, ...rows.map((r) => nTrophies(r.id))));

  const lang = () => (i18n.lang === 'fr' ? 'fr-FR' : 'en-GB');
  const day = (d: Date) => d.toLocaleDateString(lang(), { day: 'numeric', month: 'short' });
  const range = $derived(`${day(from)} – ${day(new Date(to.getTime() - 12 * 3600e3))}`);
  const label = $derived(offset === 0 ? t('recap.thisWeek') : offset === -1 ? t('recap.lastWeek') : '');
  const sinceLabel = $derived.by(() => {
    const f = all ? firstDate(all) : null;
    return f ? t('recap.since', { date: f.toLocaleDateString(lang(), { day: 'numeric', month: 'short', year: 'numeric' }) }) : '';
  });
  const ground = (cells: number) => (cells ? `+${percent((cells / MAP_CELLS) * 100)} %` : '—');
  const n = (v: number) => (v ? Math.round(v).toLocaleString(i18n.lang) : '—');
  const delta = (c: Stat) => (prevTotal ? deltaOf(c, total[c], prevTotal[c]) : null);
</script>

{#snippet change(c: Stat)}
  {@const d = delta(c)}
  {#if d}<small class="delta" class:good={d.good === true} class:bad={d.good === false} title={d.title}>{d.text}</small>{/if}
{/snippet}

<section class="card recap">
  <div class="row head">
    <h2>{mode === 'week' ? `📅 ${t('recap.title')}` : `🏛️ ${t('recap.titleAll')}`}</h2>
    <div class="tabs" role="tablist">
      <button role="tab" class="small" class:on={mode === 'week'} aria-selected={mode === 'week'} onclick={() => (mode = 'week')}>📅 {t('recap.tab.week')}</button>
      <button role="tab" class="small" class:on={mode === 'all'} aria-selected={mode === 'all'} onclick={() => (mode = 'all')}>🏛️ {t('recap.tab.all')}</button>
    </div>
    {#if mode === 'week'}
      <button class="small" onclick={() => openRecap(offset)} disabled={!data} title={t('recap.watch')}>🎬 {t('recap.watch')}</button>
    {/if}
    <span class="spacer"></span>
    {#if mode === 'week'}
      <button class="small" onclick={() => offset--} title={t('recap.prev')} aria-label={t('recap.prev')}>‹</button>
      <span class="when">{#if label}<strong>{label}</strong> · {/if}{range}</span>
      <button class="small" onclick={() => offset++} disabled={offset >= 0} title={t('recap.next')} aria-label={t('recap.next')}>›</button>
    {:else}
      <span class="when">{sinceLabel}</span>
    {/if}
  </div>

  {#if error}
    <p class="muted small">{t('recap.error')}</p>
  {:else if !shown}
    <p class="muted">…</p>
  {:else if !rows.length}
    <p class="muted">{t('recap.empty')}</p>
  {:else}
    {#if quiet}<p class="muted small quiet">🕯️ {t('recap.quiet')}</p>{/if}
    <div class="scroll">
      <table>
        <thead>
          <tr>
            <th>{t('recap.player')}</th>
            {#if mode === 'all'}<th class="num" title={t('recap.trophiesHelp')}>🏆 {t('recap.trophies')}</th>{/if}
            <th class="num">⏱ {t('recap.played')}</th>
            <th class="num">🎲 {t('recap.runs')}</th>
            <th class="num">💀 {t('recap.deaths')}</th>
            <th class="num">⚔️ {t('recap.kills')}</th>
            <th class="num">💰 {t('recap.gold')}</th>
            <th class="num" title={t('recap.groundHelp')}>🗺️ {t('recap.ground')}</th>
            <th class="num">📚 {t('recap.found')}</th>
            <th class="num">📖 {t('recap.read')}</th>
          </tr>
        </thead>
        <tbody>
          {#each rows as r (r.id)}
            <tr>
              <td><span class="dot" style:background={personColor(r.id)}></span>{personName(r.id)}</td>
              {#if mode === 'all'}
                <td class="num" class:top={rows.length > 1 && nTrophies(r.id) > 0 && nTrophies(r.id) === bestTrophies}>{n(nTrophies(r.id))}</td>
              {/if}
              <td class="num" class:top={top(r, 'played')}>{r.played ? duration(r.played) : '—'}</td>
              <td class="num" class:top={top(r, 'runs')}>{n(r.runs)}</td>
              <td class="num">{n(r.deaths)}</td>
              <td class="num" class:top={top(r, 'kills')}>{n(r.kills)}</td>
              <td class="num" class:top={top(r, 'gold')}>{n(r.gold)}</td>
              <td class="num" class:top={top(r, 'ground')}>{ground(r.ground)}</td>
              <td class="num" class:top={top(r, 'found')}>{n(r.found)}</td>
              <td class="num" class:top={top(r, 'read')}>{n(r.read)}</td>
            </tr>
          {/each}
        </tbody>
        {#if rows.length > 1 || prevTotal}
          <tfoot>
            <tr title={prevTotal ? t('recap.vsPrev') : undefined}>
              <td>{t('recap.total')}</td>
              {#if mode === 'all'}<td class="num"></td>{/if}
              <td class="num">{total.played ? duration(total.played) : '—'}{@render change('played')}</td>
              <td class="num">{n(total.runs)}{@render change('runs')}</td>
              <td class="num">{n(total.deaths)}{@render change('deaths')}</td>
              <td class="num">{n(total.kills)}{@render change('kills')}</td>
              <td class="num">{n(total.gold)}{@render change('gold')}</td>
              <td class="num"></td>
              <td class="num">{n(total.found)}{@render change('found')}</td>
              <td class="num">{n(total.read)}{@render change('read')}</td>
            </tr>
          </tfoot>
        {/if}
      </table>
    </div>
  {/if}
</section>

<style>
  .recap { margin-top: 1.5rem; }
  .head h2 { margin: 0; }
  .tabs { display: flex; }
  .tabs button { background-color: rgba(0, 0, 0, 0.35); color: var(--text-dim); border-image-source: var(--px-stone); }
  .tabs button.on { background-color: var(--stone-3); color: var(--gold-bright); border-image-source: var(--px-gold); }
  .when { min-width: 9.5rem; text-align: center; font-size: 0.92rem; }
  .scroll { overflow-x: auto; margin-top: 0.6rem; }
  table { min-width: 720px; }
  th { white-space: nowrap; }
  .num { text-align: right; white-space: nowrap; }
  .top { color: var(--gold-bright); font-weight: 700; }
  .top::before { content: '★ '; font-size: 0.8em; }
  tfoot td { color: var(--text-dim); font-weight: 700; border-bottom: none; vertical-align: top; }
  .delta { display: block; font-family: var(--font-title); font-size: 0.72rem; font-weight: 400; color: var(--text-dim); }
  .delta.good { color: var(--acid); }
  .delta.bad { color: #ff9a7a; }
  .dot { display: inline-block; width: 0.7rem; height: 0.7rem; border-radius: 50%; margin-right: 0.45rem; box-shadow: 0 0 6px currentColor; }
  .small { font-size: 0.85rem; }
  .quiet { margin: 0.6rem 0 0; }
</style>
