<script lang="ts">
  // Home page: what each player did during one week (Monday → Sunday), with arrows to browse past weeks.
  import { t, i18n } from '../lib/i18n.svelte';
  import { people, personName, personColor } from '../lib/live.svelte';
  import { books } from '../lib/stores';
  import { reads } from '../lib/reads.svelte';
  import { MAP_CELLS } from '../lib/mapMask';
  import { weekStart, loadWeek, duration, percent, isRealRun, type WeekData } from '../lib/playStats.svelte';

  let offset = $state(0);
  let data = $state<WeekData | null>(null);
  let error = $state('');
  const from = $derived(weekStart(offset));
  const to = $derived(weekStart(offset + 1));

  $effect(() => {
    const a = from, b = to;
    let alive = true;
    data = null;
    loadWeek(a, b)
      .then((d) => { if (alive) { data = d; error = ''; } })
      .catch((e) => { if (alive) error = e?.message ?? String(e); });
    return () => { alive = false; };
  });

  type Row = { id: string; played: number; runs: number; deaths: number; ground: number; found: number; read: number };
  const COLS = ['played', 'runs', 'deaths', 'ground', 'found', 'read'] as const;

  const rows = $derived.by(() => {
    const a = from.getTime(), b = to.getTime();
    const inWeek = (s: string) => { const x = Date.parse(s); return x >= a && x < b; };
    const m = new Map<string, Row>();
    const row = (id: string) => {
      let r = m.get(id);
      if (!r) { r = { id, played: 0, runs: 0, deaths: 0, ground: 0, found: 0, read: 0 }; m.set(id, r); }
      return r;
    };
    if (data) {
      const now = Date.now();
      for (const h of data.hours) { const r = row(h.player_id); r.played += h.seconds; r.ground += h.new_cells; }
      for (const x of data.runs) if (isRealRun(x, now)) row(x.player_id).runs++;
      for (const d of data.deaths) row(d.player_id).deaths++;
    }
    for (const bk of books.state.items) if (bk.found_by && inWeek(bk.created_at)) row(bk.found_by).found++;
    for (const [pid, list] of Object.entries(reads.by))
      for (const rd of Object.values(list)) if (inWeek(rd.read_at)) row(pid).read++;
    const members = new Set(people.state.items.filter((p) => p.role !== 'pending').map((p) => p.id));
    return [...m.values()]
      .filter((r) => members.has(r.id) && COLS.some((c) => r[c] > 0))
      .sort((x, y) => y.played - x.played || y.read + y.found - (x.read + x.found));
  });

  const total = $derived(Object.fromEntries(COLS.map((c) => [c, rows.reduce((s, r) => s + r[c], 0)])) as Record<(typeof COLS)[number], number>);
  const best = $derived(Object.fromEntries(COLS.map((c) => [c, Math.max(0, ...rows.map((r) => r[c]))])) as Record<(typeof COLS)[number], number>);
  const top = (r: Row, c: (typeof COLS)[number]) => rows.length > 1 && r[c] > 0 && r[c] === best[c];

  const day = (d: Date) => d.toLocaleDateString(i18n.lang === 'fr' ? 'fr-FR' : 'en-GB', { day: 'numeric', month: 'short' });
  const range = $derived(`${day(from)} – ${day(new Date(to.getTime() - 12 * 3600e3))}`);
  const label = $derived(offset === 0 ? t('recap.thisWeek') : offset === -1 ? t('recap.lastWeek') : '');
  const ground = (cells: number) => (cells ? `+${percent((cells / MAP_CELLS) * 100)} %` : '—');
  const n = (v: number) => (v ? String(v) : '—');
</script>

<section class="card recap">
  <div class="row head">
    <h2>📅 {t('recap.title')}</h2>
    <span class="spacer"></span>
    <button class="small" onclick={() => offset--} title={t('recap.prev')} aria-label={t('recap.prev')}>‹</button>
    <span class="when">{#if label}<strong>{label}</strong> · {/if}{range}</span>
    <button class="small" onclick={() => offset++} disabled={offset >= 0} title={t('recap.next')} aria-label={t('recap.next')}>›</button>
  </div>

  {#if error}
    <p class="muted small">{t('recap.error')}</p>
  {:else if !data}
    <p class="muted">…</p>
  {:else if !rows.length}
    <p class="muted">{t('recap.empty')}</p>
  {:else}
    <div class="scroll">
      <table>
        <thead>
          <tr>
            <th>{t('recap.player')}</th>
            <th class="num">⏱ {t('recap.played')}</th>
            <th class="num">🎲 {t('recap.runs')}</th>
            <th class="num">💀 {t('recap.deaths')}</th>
            <th class="num" title={t('recap.groundHelp')}>🗺️ {t('recap.ground')}</th>
            <th class="num">📚 {t('recap.found')}</th>
            <th class="num">📖 {t('recap.read')}</th>
          </tr>
        </thead>
        <tbody>
          {#each rows as r (r.id)}
            <tr>
              <td><span class="dot" style:background={personColor(r.id)}></span>{personName(r.id)}</td>
              <td class="num" class:top={top(r, 'played')}>{r.played ? duration(r.played) : '—'}</td>
              <td class="num" class:top={top(r, 'runs')}>{n(r.runs)}</td>
              <td class="num">{n(r.deaths)}</td>
              <td class="num" class:top={top(r, 'ground')}>{ground(r.ground)}</td>
              <td class="num" class:top={top(r, 'found')}>{n(r.found)}</td>
              <td class="num" class:top={top(r, 'read')}>{n(r.read)}</td>
            </tr>
          {/each}
        </tbody>
        {#if rows.length > 1}
          <tfoot>
            <tr>
              <td>{t('recap.total')}</td>
              <td class="num">{total.played ? duration(total.played) : '—'}</td>
              <td class="num">{n(total.runs)}</td>
              <td class="num">{n(total.deaths)}</td>
              <td class="num"></td>
              <td class="num">{n(total.found)}</td>
              <td class="num">{n(total.read)}</td>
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
  .when { min-width: 9.5rem; text-align: center; font-size: 0.92rem; }
  .scroll { overflow-x: auto; margin-top: 0.6rem; }
  table { min-width: 560px; }
  th { white-space: nowrap; }
  .num { text-align: right; white-space: nowrap; }
  .top { color: var(--gold-bright); font-weight: 700; }
  .top::before { content: '★ '; font-size: 0.8em; }
  tfoot td { color: var(--text-dim); font-weight: 700; border-bottom: none; }
  .dot { display: inline-block; width: 0.7rem; height: 0.7rem; border-radius: 50%; margin-right: 0.45rem; box-shadow: 0 0 6px currentColor; }
  .small { font-size: 0.85rem; }
</style>
