<script lang="ts">
  // Two players face to face over everything recorded since the beginning: each line goes to
  // whoever did more (or less, for deaths and damage taken), with a score and their time together.
  import { t, i18n, type Key } from '../lib/i18n.svelte';
  import { auth } from '../lib/auth.svelte';
  import { people, personName, personColor } from '../lib/live.svelte';
  import { fog, exploredCells } from '../lib/fogStore.svelte';
  import { MAP_CELLS } from '../lib/mapMask';
  import { duration, percent, type WeekData } from '../lib/playStats.svelte';
  import {
    playerWeeks, duos, fmtStat, AWARDS, ALL_FROM, allTo, LOWER_IS_BETTER, type Trophy, type Stat,
  } from '../lib/weekly.svelte';

  let { all, trophies }: { all: WeekData | null; trophies: Map<string, Trophy[]> | null } = $props();

  const members = $derived(people.state.items.filter((p) => p.role !== 'pending'));
  const rows = $derived(all ? playerWeeks(all, ALL_FROM, allTo()) : []);
  const rowOf = (id: string) => rows.find((r) => r.id === id);

  // default match-up: me against the one who played the most besides me
  let pickA = $state('');
  let pickB = $state('');
  const a = $derived(pickA || (members.some((p) => p.id === auth.profile?.id) ? auth.profile!.id : members[0]?.id ?? ''));
  const b = $derived(pickB || ([...rows].filter((r) => r.id !== a).sort((x, y) => y.played - x.played)[0]?.id
    ?? members.find((p) => p.id !== a)?.id ?? ''));

  type Line = { key: string; icon: string; label: string; va: number; vb: number; fmt: (v: number) => string; lower?: boolean };
  const LINE_STATS: Stat[] = ['played', 'runs', 'longest', 'kills', 'gold', 'shots', 'kicks', 'damage', 'deaths', 'found', 'read', 'mixtures'];

  const lines = $derived.by<Line[]>(() => {
    if (!a || !b) return [];
    fog.version; // explored map follows the live fog
    const ra = rowOf(a), rb = rowOf(b);
    const out: Line[] = [
      { key: 'trophies', icon: '🏆', label: t('recap.trophies'), va: trophies?.get(a)?.length ?? 0, vb: trophies?.get(b)?.length ?? 0, fmt: (v) => v.toLocaleString(i18n.lang) },
      { key: 'map', icon: '🗺️', label: t('players.explored'), va: exploredCells(a), vb: exploredCells(b), fmt: (v) => `${percent((v / MAP_CELLS) * 100)} %` },
    ];
    for (const s of LINE_STATS) {
      const award = AWARDS.find((x) => x.id === s)!;
      out.push({
        key: s, icon: award.icon, label: t(`rival.${s}` as Key), va: ra?.[s] ?? 0, vb: rb?.[s] ?? 0,
        fmt: (v) => (s === 'played' || s === 'longest' ? duration(v) : fmtStat(s, v)), lower: LOWER_IS_BETTER.has(s),
      });
    }
    return out.filter((l) => l.va > 0 || l.vb > 0);
  });

  /** 'a' | 'b' | null (tie) */
  const winner = (l: Line) => (l.va === l.vb ? null : (l.va > l.vb) !== !!l.lower ? 'a' : 'b');
  const score = $derived({ a: lines.filter((l) => winner(l) === 'a').length, b: lines.filter((l) => winner(l) === 'b').length });
  const together = $derived.by(() => {
    if (!all || !a || !b) return 0;
    const pair = duos(all, rows).find((d) => (d.a === a && d.b === b) || (d.a === b && d.b === a));
    return pair?.v ?? 0;
  });
  const bar = (v: number, l: Line) => `${Math.max(l.va, l.vb) ? (v / Math.max(l.va, l.vb)) * 100 : 0}%`;
  const initial = (id: string) => personName(id).slice(0, 1).toUpperCase();
</script>

<section class="card rivalry" id="rivalry">
  <div class="row head">
    <h2>⚔️ {t('rival.title')}</h2>
    <span class="spacer"></span>
    <select bind:value={() => a, (v) => (pickA = v)} aria-label={t('rival.pickA')}>
      {#each members as p (p.id)}<option value={p.id} disabled={p.id === b}>{p.username}</option>{/each}
    </select>
    <span class="vs-small">vs</span>
    <select bind:value={() => b, (v) => (pickB = v)} aria-label={t('rival.pickB')}>
      {#each members as p (p.id)}<option value={p.id} disabled={p.id === a}>{p.username}</option>{/each}
    </select>
  </div>

  {#if !all}
    <p class="muted">…</p>
  {:else if !a || !b || a === b}
    <p class="muted">{t('rival.needTwo')}</p>
  {:else}
    <div class="faceoff">
      <div class="side left" style:--c={personColor(a)}>
        <span class="av">{initial(a)}</span><strong>{personName(a)}</strong>
      </div>
      <div class="score">
        <span class:lead={score.a > score.b}>{score.a}</span><i>–</i><span class:lead={score.b > score.a}>{score.b}</span>
      </div>
      <div class="side right" style:--c={personColor(b)}>
        <strong>{personName(b)}</strong><span class="av">{initial(b)}</span>
      </div>
    </div>

    {#if lines.length}
      <div class="lines">
        {#each lines as l (l.key)}
          {@const w = winner(l)}
          <div class="line">
            <div class="val left" class:win={w === 'a'} style:--c={personColor(a)}>
              <span class="num">{w === 'a' ? '★ ' : ''}{l.fmt(l.va)}</span>
              <span class="track"><i style:width={bar(l.va, l)}></i></span>
            </div>
            <div class="stat" title={l.lower ? t('rival.lowerWins') : undefined}>
              <span class="sicon">{l.icon}</span><span class="slabel">{l.label}{l.lower ? ' ↓' : ''}</span>
            </div>
            <div class="val right" class:win={w === 'b'} style:--c={personColor(b)}>
              <span class="track"><i style:width={bar(l.vb, l)}></i></span>
              <span class="num">{l.fmt(l.vb)}{w === 'b' ? ' ★' : ''}</span>
            </div>
          </div>
        {/each}
      </div>
    {:else}
      <p class="muted">{t('rival.nothing')}</p>
    {/if}

    {#if together > 0}
      <p class="together">🤝 {t('rival.together', { d: duration(together) })}</p>
    {/if}
    <p class="muted small">{t('rival.help')}</p>
  {/if}
</section>

<style>
  .rivalry { margin-top: 1.5rem; }
  .head h2 { margin: 0; }
  select { width: auto; }
  .vs-small { font-family: var(--font-title); color: var(--text-dim); }

  .faceoff { display: grid; grid-template-columns: 1fr auto 1fr; align-items: center; gap: 1rem; margin: 1rem 0 0.8rem; }
  .side { display: flex; align-items: center; gap: 0.6rem; font-family: var(--font-title); font-size: clamp(1.2rem, 3vw, 1.8rem); color: var(--c); text-shadow: 0 0 14px var(--c), 2px 2px 0 #000; min-width: 0; }
  .side.left { justify-content: flex-end; }
  .side strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .av { width: 1.6em; height: 1.6em; flex: none; display: grid; place-items: center; font-size: 0.75em; background: var(--c); color: #111; text-shadow: none; box-shadow: 0 0 14px var(--c); }
  .score { display: flex; align-items: baseline; gap: 0.5rem; font-family: var(--font-title); font-size: clamp(1.6rem, 4vw, 2.4rem); color: var(--text-dim); }
  .score i { font-style: normal; }
  .score .lead { color: var(--gold-bright); text-shadow: 0 0 16px rgba(255, 190, 80, 0.6), 2px 2px 0 #000; }

  .lines { display: grid; gap: 0.25rem; }
  .line { display: grid; grid-template-columns: 1fr minmax(7.5rem, auto) 1fr; align-items: center; gap: 0.7rem; padding: 0.2rem 0; border-bottom: 1px dotted rgba(70, 56, 86, 0.6); }
  .val { display: flex; align-items: center; gap: 0.5rem; min-width: 0; }
  .val.left { justify-content: flex-end; }
  .val .num { white-space: nowrap; font-size: 0.92rem; color: var(--text-dim); }
  .val.win .num { color: var(--gold-bright); font-weight: 700; }
  .track { flex: 1; max-width: 9rem; height: 6px; background: rgba(0, 0, 0, 0.35); display: flex; }
  .val.left .track { justify-content: flex-end; }
  .track i { display: block; height: 100%; background: var(--c); opacity: 0.55; transition: width 0.4s; }
  .val.win .track i { opacity: 1; box-shadow: 0 0 8px var(--c); }
  .stat { display: flex; flex-direction: column; align-items: center; text-align: center; line-height: 1.1; }
  .sicon { font-size: 1.1rem; }
  .slabel { font-size: 0.76rem; color: var(--text-dim); font-family: var(--font-title); letter-spacing: 0.03em; }
  .together { text-align: center; margin: 0.8rem 0 0.2rem; font-family: var(--font-title); color: #ffb3ea; }
  .small { font-size: 0.82rem; text-align: center; }
  @media (max-width: 600px) {
    .track { display: none; }
    .line { grid-template-columns: 1fr minmax(5.5rem, auto) 1fr; gap: 0.4rem; }
  }
</style>
