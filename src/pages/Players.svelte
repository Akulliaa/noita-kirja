<script lang="ts">
  import { supabase } from '../lib/supabase';
  import { people } from '../lib/live.svelte';
  import { fog, startFog, exploredCells } from '../lib/fogStore.svelte';
  import { books, notes, glyphs, pins } from '../lib/stores';
  import { alchemy } from '../lib/alchemy.svelte';
  import { points, rankOf, TITLES, titleLevel, activeDays, alchemyScore, alchemyGoal, type Contrib } from '../lib/ranks';
  import { secrets, secretsOf, startSecrets } from '../lib/secrets.svelte';
  import { auth } from '../lib/auth.svelte';
  import { t, i18n, type Key } from '../lib/i18n.svelte';
  import { MAP_CELLS } from '../lib/mapMask';
  import { positions, startPositions, ageSeconds } from '../lib/positions.svelte';
  import { readCount } from '../lib/reads.svelte';
  import { playStats, loadPlayStats, summaryOf, journalOf, causeLabel, duration, percent, type WeekData } from '../lib/playStats.svelte';
  import { loadAll, trophiesOf, trophyIcon, trophyName, weekName, type Trophy, type TrophyId } from '../lib/weekly.svelte';
  import Rivalry from '../components/Rivalry.svelte';
  import { mods, modStatus, startModVersions } from '../lib/modVersions.svelte';

  const JOURNAL_MAX = 10;
  const when = (s: string) => new Date(s).toLocaleString(i18n.lang === 'fr' ? 'fr-FR' : 'en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
  startPositions();
  startModVersions();
  loadPlayStats(); // fresh numbers on each visit

  // weekly trophies (computed from everything recorded since the beginning)
  let allData = $state<WeekData | null>(null);
  loadAll().then((d) => (allData = d)).catch(() => {});
  const trophies = $derived(allData ? trophiesOf(allData) : null);
  /** A player's trophies grouped by award, most won first. */
  function trophyGroups(list: Trophy[] | undefined) {
    const m = new Map<TrophyId, Date[]>();
    for (const tr of list ?? []) (m.get(tr.id) ?? m.set(tr.id, []).get(tr.id)!).push(tr.week);
    return [...m].map(([id, weeks]) => ({ id, weeks: weeks.sort((a, b) => b.getTime() - a.getTime()) }))
      .sort((a, b) => b.weeks.length - a.weeks.length);
  }

  startFog(); books.start(); notes.start(); glyphs.start(); pins.start(); startSecrets();

  type Dated = { created_by: string | null; created_at: string };
  /** Contributions of a player  + days active + confirmed notes. */
  function contrib(id: string): Contrib & { days: number; confirmed: number } {
    const dates = (arr: Dated[]) => arr.filter((x) => x.created_by === id).map((x) => x.created_at);
    const d = {
      notes: dates(notes.state.items),
      books: books.state.items.filter((b) => b.found_by === id).map((b) => b.created_at),
      mixtures: dates(alchemy.mixtures),
      runes: dates(glyphs.state.items),
      pins: dates(pins.state.items),
    };
    return {
      notes: d.notes.length,
      books: d.books.length,
      mixtures: alchemyScore(alchemy.mixtures.filter((m) => m.created_by === id)),
      runes: d.runes.length,
      pins: d.pins.length,
      days: activeDays(Object.values(d).flat()),
      confirmed: notes.state.items.filter((n) => n.created_by === id && (n.status === 'confirmed' || n.status === 'done')).length,
    };
  }


  const members = $derived(people.state.items.filter((p) => p.role !== 'pending'));
  const rows = $derived.by(() => {
    fog.version;
    return members
      .map((p) => ({ p, cells: exploredCells(p.id), books: books.state.items.filter((b) => b.found_by === p.id).length }))
      .sort((a, b) => (a.p.role === b.p.role ? b.cells - a.cells : a.p.role === 'admin' ? -1 : 1));
  });
  const maxCells = $derived(Math.max(1, ...rows.map((r) => r.cells)));

  async function setColor(c: string) {
    if (!auth.profile) return;
    const { error } = await supabase.from('profiles').update({ color: c }).eq('id', auth.profile.id);
    if (error) alert(error.message);
    else auth.profile.color = c;
  }

  const goal = $derived(alchemyGoal(alchemy.elements.length, members.length));
  const pct = (cells: number) => ((cells / MAP_CELLS) * 100).toLocaleString(i18n.lang, { maximumFractionDigits: 2 });
  const fmt = (s: string) => new Date(s).toLocaleDateString(i18n.lang === 'fr' ? 'fr-FR' : 'en-GB');
</script>

<div class="row head">
  <h1>🧙 {t('nav.players')}</h1>
  <span class="spacer"></span>
  <button onclick={() => document.getElementById('rivalry')?.scrollIntoView({ behavior: 'smooth' })}>⚔️ {t('rival.title')}</button>
  <a class="btn" href="#/tracker">🎮 {t('nav.tracker')}</a>
  <a class="btn" href="#/map">🌍 {t('map.global')}</a>
</div>

<div class="grid">
  {#each rows as { p, cells, books: nb } (p.id)}
    {@const c = contrib(p.id)}
    {@const pts = points(c)}
    {@const r = rankOf(pts)}
    {@const nread = readCount(p.id)}
    {@const stats = { ...c, explored: (cells / MAP_CELLS) * 100, alchemyGoal: goal, read: nread }}
    <div class="card player" style:--c={p.color}>
      <div class="row top">
        <span class="avatar">{p.username.slice(0, 1).toUpperCase()}</span>
        <div>
          <h3>{p.username}</h3>
          <span class="badge {p.role}">{t(`role.${p.role}` as Key)}</span>
          {#if positions.now && ageSeconds(p.id) !== null}
            {@const a = ageSeconds(p.id)!}
            {#if a < 120}<span class="badge live">🟢 {t('trk.inGame')}</span>
            {:else}<span class="muted small"> · {t('trk.seen', { date: fmt(positions.items[p.id].updated_at) })}</span>{/if}
          {/if}
          {#if modStatus(p.id)}
            {@const ok = modStatus(p.id) === 'latest'}
            <div class="modv small" class:ok title={t(ok ? 'mod.latestTip' : 'mod.oldTip', { date: fmt(mods.items[p.id].downloaded_at) })}>
              🎮 {ok ? '✔' : '⚠'} {t(ok ? 'mod.latest' : 'mod.old')}
            </div>
          {/if}
        </div>
        <span class="spacer"></span>
        {#if p.id === auth.profile?.id}
          <label class="color" title={t('players.myColor')}>
            <input type="color" value={p.color} onchange={(e) => setColor((e.target as HTMLInputElement).value)} />
          </label>
        {/if}
      </div>

      <div class="rank" title={t('fx.rankDetail', { notes: c.notes, books: c.books, mixtures: c.mixtures, runes: c.runes, pins: c.pins })}>
        <span class="ricon">{r.cur.icon}</span>
        <div class="rtext">
          <strong>{r.cur.name[i18n.lang]}</strong>
          <span class="muted small">{t('fx.points', { n: pts })}{#if r.next} · {t('fx.nextRank', { name: r.next.name[i18n.lang], n: Math.round((r.next.min - pts) * 10) / 10 })}{/if}</span>
          <div class="rbar"><div style:width={`${Math.round(r.progress * 100)}%`}></div></div>
        </div>
      </div>

      <!-- special titles: unlocked ones shine, locked ones show what is still needed -->
      <div class="titles">
        {#each TITLES as ti (ti.id)}
          {@const lv = titleLevel(ti, stats)}
          {@const val = ti.stat === 'explored' || ti.relativeTo ? lv.value.toLocaleString(i18n.lang, { maximumFractionDigits: ti.relativeTo ? 1 : 2 }) : lv.value}
          <span class="title lv{lv.level}"
            title={(lv.cur ? lv.cur.name[i18n.lang] + ' — ' : '') + `${val} ${ti.what[i18n.lang]}` +
              (lv.next ? ' · ' + t('fx.titleNext', { name: lv.next.name[i18n.lang], n: lv.next.n }) : ' · ' + t('fx.titleMax'))}>
            <span class="ticon">{lv.level ? ti.icon : '🔒'}</span>
            <span class="tname">{lv.cur ? lv.cur.name[i18n.lang] : ti.tiers[0].name[i18n.lang]}</span>
            <span class="pips">{#each ti.tiers as _, k}<i class:on={k < lv.level}></i>{/each}</span>
          </span>
        {/each}
      </div>

      <!-- hidden secret titles: found in the game itself, through the tracker -->
      {#if secrets.loaded && secrets.total}
        {@const sec = secretsOf(p.id)}
        <div class="titles">
          {#each sec as s (s.g.id)}
            <span class="title secret" title={`${t('fx.secretTitle')} — ${s.cur![i18n.lang]}` +
              (s.next ? ' · ' + t('fx.secretMore') : ' · ' + t('fx.titleMax'))}>
              <span class="ticon">{s.g.icon}</span>
              <span class="tname">{s.cur![i18n.lang]}</span>
              <span class="pips">{#each s.g.tiers as _, k}<i class:on={k < s.level}></i>{/each}</span>
            </span>
          {/each}
          <span class="title lv0 hidden" title={t('fx.secretHint')}>
            <span class="ticon">🗝️</span><span class="tname">{t('fx.secrets', { n: sec.length, total: secrets.total })}</span>
          </span>
        </div>
      {/if}

      <!-- weekly trophies: first place in a category of the weekly recap -->
      {#if trophies?.get(p.id)?.length}
        {@const groups = trophyGroups(trophies.get(p.id))}
        <div class="trophies">
          <span class="muted small" title={t('trophy.help')}>🏆 {t('trophy.title', { n: trophies.get(p.id)!.length })}</span>
          <div class="titles">
            {#each groups as g (g.id)}
              <span class="title trophy" title={`${trophyName(g.id)} — ${g.weeks.map(weekName).join(', ')}`}>
                <span class="ticon">{trophyIcon(g.id)}</span>
                <span class="tname">{trophyName(g.id)}</span>
                {#if g.weeks.length > 1}<b class="times">×{g.weeks.length}</b>{/if}
              </span>
            {/each}
          </div>
        </div>
      {/if}

      <div class="stat">
        <span>{t('players.explored')}</span>
        <strong>{pct(cells)} %</strong>
      </div>
      <div class="bar"><div style:width={`${(cells / maxCells) * 100}%`}></div></div>
      <div class="row muted small">
        <span>📖 {t('players.books', { n: nb, r: nread })}</span>
        <span class="spacer"></span>
        <span>{t('admin.since')} {fmt(p.created_at)}</span>
      </div>

      <!-- averages over the runs recorded by the tracker -->
      {#if playStats.loaded && !playStats.error}
        {@const s = summaryOf(p.id)}
        <div class="runs" title={t('stats.help')}>
          <div class="rhead">
            <strong>🎲 {t('stats.runs', { n: s.runs })}</strong>
            {#if s.played >= 60}<span class="muted small">⏱ {t('stats.played', { d: duration(s.played) })}</span>{/if}
          </div>
          {#if s.runs || s.deaths}
            <dl>
              <dt>{t('stats.avgRun')}</dt><dd>{duration(s.avgRun)}</dd>
              <dt>{t('stats.avgLife')}</dt><dd>{duration(s.avgLife)}</dd>
              <dt>{t('stats.avgMap')}</dt><dd>{s.avgPct == null ? '—' : `${percent(s.avgPct)} %`}</dd>
              <dt>{t('stats.longest')}</dt><dd>{duration(s.bestRun)}</dd>
              <dt>{t('stats.widest')}</dt><dd>{s.bestPct == null ? '—' : `${percent(s.bestPct)} %`}</dd>
            </dl>
          {:else}
            <span class="muted small">{t('stats.none')}</span>
          {/if}
          {#if s.deaths}
            <div class="causes">
              <span class="muted small">💀 {t('stats.deaths', { n: s.deaths })}</span>
              <ol>
                {#each s.causes as c, i (i)}<li><span class="cname">{c.label}</span> <span class="muted">×{c.n}</span></li>{/each}
              </ol>
            </div>
          {/if}
        </div>

      {/if}

      <!-- run journal: the latest runs and how each one ended (always shown, empty until a run is recorded) -->
      {#if playStats.loaded}
        {@const runs = playStats.error ? [] : journalOf(p.id)}
        <details class="journal">
          <summary>📜 {t('journal.title', { n: runs.length })}</summary>
          {#if playStats.error}
            <p class="muted small">{t('recap.error')}</p>
          {:else if !runs.length}
            <p class="muted small">{t('journal.empty')}</p>
          {:else}
            <ol>
              {#each runs.slice(0, JOURNAL_MAX) as j (j.run.id)}
                {@const lastDeath = j.deaths[j.deaths.length - 1]}
                <li class:live={j.live}>
                  <span class="jdate">{when(j.run.started_at)}</span>
                  <span class="jstats">
                    <span title={t('journal.length')}>⏱ {duration(j.run.seconds)}</span>
                    {#if j.pct > 0}<span title={t('journal.map')}>🗺️ {percent(j.pct)} %</span>{/if}
                    {#if j.run.kills}<span title={t('recap.kills')}>⚔️ {j.run.kills.toLocaleString(i18n.lang)}</span>{/if}
                    {#if j.run.gold}<span title={t('recap.gold')}>💰 {j.run.gold.toLocaleString(i18n.lang)}</span>{/if}
                  </span>
                  <span class="jend">
                    {#if j.live}🟢 {t('journal.live')}
                    {:else if lastDeath}💀 {causeLabel(lastDeath)}{#if j.deaths.length > 1} <span class="muted">({t('journal.deaths', { n: j.deaths.length })})</span>{/if}
                    {:else}<span class="muted">⏹ {t('journal.stopped')}</span>{/if}
                  </span>
                </li>
              {/each}
            </ol>
            {#if runs.length > JOURNAL_MAX}<p class="muted small">{t('journal.older', { n: runs.length - JOURNAL_MAX })}</p>{/if}
          {/if}
        </details>
      {/if}

      <a class="btn mapbtn" href={`#/map?player=${p.id}`}>🗺️ {t('players.seeMap')}</a>
    </div>
  {/each}
</div>

<Rivalry all={allData} {trophies} />

<style>
  .head h1 { margin: 0; }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(270px, 1fr)); gap: 1rem; margin-top: 1rem; }
  .player { border-top: 4px solid var(--c); display: grid; gap: 0.6rem; }
  .top { flex-wrap: nowrap; }
  .top h3 { margin: 0 0 0.2rem; }
  .avatar {
    width: 2.8rem; height: 2.8rem; border-radius: 50%; display: grid; place-items: center;
    background: var(--c); color: #111; font-family: var(--font-title); font-weight: 800; font-size: 1.3rem;
    box-shadow: 0 0 12px var(--c);
  }
  .color input { width: 2.2rem; height: 2.2rem; }
  .stat { display: flex; justify-content: space-between; align-items: baseline; }
  .stat strong { font-family: var(--font-title); color: var(--gold-bright); font-size: 1.2rem; }
  .bar { height: 8px; border-radius: 2px; background: rgba(0, 0, 0, 0.35); overflow: hidden; }
  .bar div { height: 100%; background: var(--c); border-radius: 2px; transition: width 0.4s; }
  .small { font-size: 0.85rem; }
  .badge.live { color: #9fd27a; margin-left: 0.3rem; }
  .modv { margin-top: 0.25rem; color: var(--gold-bright); cursor: help; }
  .modv.ok { color: #9fd27a; }
  .mapbtn { justify-content: center; }
  .rank {
    display: flex; gap: 0.6rem; align-items: center; padding: 0.45rem 0.6rem;
    background: linear-gradient(90deg, rgba(255, 190, 80, 0.12), transparent); border-left: 3px solid var(--gold);
  }
  .ricon { font-size: 1.7rem; filter: drop-shadow(1px 1px 0 #000); }
  .rtext { flex: 1; display: grid; gap: 0.15rem; min-width: 0; }
  .rtext strong { font-family: var(--font-title); color: var(--gold-bright); font-size: 1.1rem; letter-spacing: 0.03em; }
  .titles { display: flex; flex-wrap: wrap; gap: 0.3rem; }
  .title {
    display: inline-flex; align-items: center; gap: 0.3rem; padding: 0.1rem 0.45rem; font-size: 0.8rem;
    border: 1px solid rgba(255, 255, 255, 0.12); background: rgba(0, 0, 0, 0.25); color: var(--text-dim); cursor: help;
  }
  .title.lv0 { opacity: 0.5; }
  .title.lv1 { color: #e6d3a8; border-color: #8f7232; }
  .title.lv2 { color: var(--gold-bright); border-color: var(--gold); background: rgba(255, 190, 80, 0.1); }
  .title.lv3 { color: #f3e6ff; border-color: var(--magic); background: rgba(180, 108, 255, 0.18); box-shadow: 0 0 8px rgba(180, 108, 255, 0.4); }
  .title.secret {
    color: #d8fff4; border-color: #3fd0b0; background: linear-gradient(90deg, rgba(63, 208, 176, 0.22), rgba(180, 108, 255, 0.18));
    box-shadow: 0 0 10px rgba(63, 208, 176, 0.45); text-shadow: 0 0 6px rgba(63, 208, 176, 0.7);
  }
  .title.hidden { font-style: italic; }
  .trophies { display: grid; gap: 0.3rem; }
  .title.trophy {
    color: #fff1cf; border-color: var(--gold); background: linear-gradient(90deg, rgba(255, 190, 80, 0.22), rgba(255, 190, 80, 0.05));
    box-shadow: 0 0 8px rgba(255, 190, 80, 0.3);
  }
  .times { color: var(--gold-bright); font-family: var(--font-title); }
  .pips { display: inline-flex; gap: 2px; }
  .pips i { width: 5px; height: 5px; background: rgba(255, 255, 255, 0.15); }
  .pips i.on { background: currentColor; }
  .runs { display: grid; gap: 0.35rem; padding: 0.5rem 0.6rem; background: rgba(0, 0, 0, 0.22); border-left: 3px solid var(--c); }
  .rhead { display: flex; justify-content: space-between; align-items: baseline; gap: 0.5rem; flex-wrap: wrap; }
  .runs dl { display: grid; grid-template-columns: 1fr auto; gap: 0.15rem 0.8rem; margin: 0; font-size: 0.88rem; }
  .runs dt { color: var(--text-dim); }
  .runs dd { margin: 0; text-align: right; font-weight: 700; color: var(--gold-bright); white-space: nowrap; }
  .causes ol { margin: 0.2rem 0 0; padding-left: 1.4rem; font-size: 0.88rem; }
  .cname { font-weight: 700; }
  .journal { background: rgba(0, 0, 0, 0.22); border-left: 3px solid var(--c); padding: 0.35rem 0.6rem; }
  .journal summary { cursor: pointer; font-weight: 700; font-size: 0.92rem; color: var(--gold); }
  .journal ol { list-style: none; margin: 0.4rem 0 0; padding: 0; display: grid; gap: 0.3rem; }
  .journal li { display: grid; gap: 0.05rem; padding: 0.3rem 0 0.3rem 0.5rem; border-left: 2px solid rgba(255, 255, 255, 0.12); font-size: 0.84rem; }
  .journal li.live { border-left-color: #6f9a4a; }
  .jdate { color: var(--text-dim); font-size: 0.78rem; }
  .jstats { display: flex; flex-wrap: wrap; gap: 0.15rem 0.7rem; font-weight: 700; color: var(--gold-bright); }
  .jend { overflow-wrap: anywhere; }
  .rbar { height: 4px; background: rgba(0, 0, 0, 0.4); }
  .rbar div { height: 100%; background: linear-gradient(90deg, var(--gold), var(--gold-bright)); }
</style>
