<script lang="ts">
  import { supabase } from '../../lib/supabase';
  import { notes } from '../../lib/stores';
  import { personName } from '../../lib/live.svelte';
  import { isAdmin } from '../../lib/auth.svelte';
  import { go } from '../../lib/router.svelte';
  import { t, i18n, type Key } from '../../lib/i18n.svelte';
  import { KIND_ICON } from '../../lib/noteMeta';
  import type { NoteVersion } from '../../lib/types';
  import Markdown from '../../components/Markdown.svelte';
  import QuestView from '../../components/QuestView.svelte';
  import { hasSteps } from '../../lib/quest';
  import StatusBadge from '../../components/StatusBadge.svelte';
  import { lt, untranslated } from '../../lib/loc';
  import { i18n as I } from '../../lib/i18n.svelte';
  import WaxSeal from '../../components/WaxSeal.svelte';
  import { takeStamp, reducedMotion } from '../../lib/fx';
  import { sfx } from '../../lib/sound.svelte';
  import { route } from '../../lib/router.svelte';
  import { startSpoilers, noteHidden, stepsHidden, linkedBooks, bookHidden, shown } from '../../lib/spoilers.svelte';
  import { myRead } from '../../lib/reads.svelte';
  import { parseQuest } from '../../lib/quest';
  let showOriginal = $state(false);

  // embedded = shown in a peek window (no "back" link; the step comes from the window)
  let { id, embedded = false, step = null }: { id: string; embedded?: boolean; step?: number | null } = $props();
  const note = $derived(notes.get(id));
  const goStep = $derived(embedded ? step : Number(route.query.get('step')) || null);

  startSpoilers();
  const isQuest = $derived(!!note && note.kind === 'quest' && hasSteps(note.body));
  const hidden = $derived(!!note && noteHidden(note));
  const someStepsHidden = $derived(!!note && isQuest && !hidden && stepsHidden(note, parseQuest(note.body).steps).some(Boolean));
  const books = $derived(linkedBooks(note));

  // Wax seal on confirmed / done notes; pressed with an animation when it just became so
  // (saved from the editor, ticked in the quest view, or changed live by someone else).
  const sealKind = $derived(note?.status === 'confirmed' || note?.status === 'done' ? note.status : null);
  let stampNow = $state(0);
  let lastStatus: string | undefined;
  $effect(() => {
    const s = note?.status;
    if (!s) return;
    const sealed = s === 'confirmed' || s === 'done';
    const fresh = lastStatus === undefined ? takeStamp(id) : lastStatus !== s;
    lastStatus = s;
    if (sealed && fresh && !reducedMotion()) {
      stampNow++;
      setTimeout(() => sfx('stamp'), 280);
    }
  });

  let showHistory = $state(false);
  let versions = $state<NoteVersion[]>([]);
  let picked = $state<NoteVersion | null>(null);

  async function loadHistory() {
    const { data } = await supabase.from('note_history').select('*').eq('note_id', id).order('edited_at', { ascending: false });
    versions = (data as NoteVersion[]) ?? [];
    picked = null;
  }
  $effect(() => { if (showHistory) loadHistory(); });

  async function restore(v: NoteVersion) {
    if (!confirm(t('notes.restoreConfirm'))) return;
    const { error } = await supabase.from('notes')
      .update({ title: v.title, body: v.body, status: v.status, tags: v.tags, kind: v.kind }).eq('id', id);
    if (error) return alert(error.message);
    await loadHistory();
  }

  async function remove() {
    if (!note || !confirm(t('notes.deleteConfirm', { title: note.title }))) return;
    const { error } = await supabase.from('notes').delete().eq('id', id);
    if (error) return alert(error.message);
    go('/notes');
  }

  const fmt = (s: string) =>
    new Date(s).toLocaleString(i18n.lang === 'fr' ? 'fr-FR' : 'en-GB', { dateStyle: 'medium', timeStyle: 'short' });
</script>

{#if !embedded}<a class="back" href="#/notes">← {t('nav.notes')}</a>{/if}

{#if !notes.state.loaded}
  <p class="muted">{t('common.loading')}</p>
{:else if !note}
  <div class="card muted">{t('notes.notFound')}</div>
{:else}
  <article class="card">
    {#if sealKind}
      {#key stampNow}
        <div class="sealpos"><WaxSeal kind={sealKind} stamp={stampNow > 0} title={t(`status.${sealKind}` as Key)} /></div>
      {/key}
    {/if}
    <header class:sealed={!!sealKind}>
      <div class="row">
        <span class="kind">{KIND_ICON[note.kind]}</span>
        <h1>{showOriginal ? note.title : lt(note, 'title')}</h1>
      </div>
      <div class="row meta">
        <span class="badge kindb">{t(`kind.${note.kind}` as Key)}</span>
        <StatusBadge status={note.status} />
        {#each note.tags as tg}<span class="tag">#{tg}</span>{/each}
        <span class="spacer"></span>
        <span class="muted small">
          {t('notes.by', { name: personName(note.created_by) })} · {t('notes.updated', { name: personName(note.updated_by), date: fmt(note.updated_at) })}
        </span>
      </div>
      <div class="row actions">
        {#if isAdmin()}
          <a class="btn small" href={`#/notes/${note.id}/edit`}>✏️ {t('alc.edit')}</a>
        {/if}
        <button class="small" class:on={showHistory} onclick={() => (showHistory = !showHistory)}>🕓 {t('notes.history')}</button>
        {#if isAdmin()}<button class="small danger" onclick={remove}>🗑 {t('admin.delete')}</button>{/if}
      </div>
    </header>

    {#if showHistory}
      <section class="history">
        {#if versions.length === 0}
          <p class="muted">{t('notes.noHistory')}</p>
        {:else}
          <ul>
            {#each versions as v (v.id)}
              <li class:sel={picked?.id === v.id}>
                <button class="ghost small" onclick={() => (picked = picked?.id === v.id ? null : v)}>
                  {fmt(v.edited_at)} — {personName(v.edited_by)}
                </button>
                {#if isAdmin()}<button class="small" onclick={() => restore(v)}>↩ {t('notes.restore')}</button>{/if}
              </li>
            {/each}
          </ul>
          {#if picked}
            <div class="old">
              <h3>{picked.title}</h3>
              <div class:blurred={hidden || someStepsHidden}><Markdown source={picked.body} /></div>
            </div>
          {/if}
        {/if}
      </section>
    {/if}

    <div class="divider"></div>
    {#if note.lang !== I.lang}
      <p class="muted small trline">
        {#if untranslated(note, 'body') || untranslated(note, 'title')}⏳ {t('tr.pending')}{:else}🌐 {t('tr.auto', { lang: note.lang.toUpperCase() })}{/if}
        <button class="ghost small" onclick={() => (showOriginal = !showOriginal)}>{showOriginal ? t('tr.showTranslation') : t('tr.showOriginal')}</button>
      </p>
    {/if}
    {#if hidden || someStepsHidden}
      <div class="veil">
        <span>🙈 {t(hidden ? 'spoil.note' : 'spoil.steps')}</span>
        <button class="small" onclick={() => shown.add(note.id)}>{t('read.showAnyway')}</button>
      </div>
    {/if}
    {#if isQuest}
      <QuestView {note} {showOriginal} step={goStep} />
    {:else if note.body.trim()}
      <div class:blurred={hidden} aria-hidden={hidden}><Markdown source={showOriginal ? note.body : lt(note, 'body')} /></div>
    {:else}<p class="muted">{t('md.empty')}</p>{/if}
    {#if note.kind === 'quest' && !hasSteps(note.body) && isAdmin()}
      <p class="muted small tip">💡 {t('quest.tip')} <a href={`#/notes/${note.id}/edit`}>{t('alc.edit')}</a></p>
    {/if}

    {#if books.length}
      <section class="linked">
        <h3>📚 {t('notes.books')}</h3>
        <div class="row">
          {#each books as b (b.id)}
            <a class="bookchip" href={`#/library/${b.id}`} title={bookHidden(b) ? t('read.hiddenExcerpt') : ''}>
              📖 {lt(b, 'title')}{#if myRead(b.id)}<span class="readok"> ✓</span>{:else if bookHidden(b)}<span> 🙈</span>{/if}
            </a>
          {/each}
        </div>
      </section>
    {/if}
  </article>
{/if}

<style>
  .back { display: inline-block; margin-bottom: 0.8rem; text-decoration: none; }
  header h1 { margin: 0; }
  .kind { font-size: 1.8rem; }
  .meta { margin-top: 0.6rem; gap: 0.45rem; }
  .kindb { color: var(--text-dim); }
  .tag { font-size: 0.85rem; color: #9cc3df; }
  .small { font-size: 0.85rem; }
  .actions { margin-top: 0.8rem; gap: 0.4rem; }
  .on { border-color: var(--gold-bright); background: rgba(212, 175, 85, 0.25); }
  .history { margin-top: 1rem; padding: 0.8rem; border: 1px dashed var(--gold-dim); border-radius: 2px; }
  .history ul { list-style: none; margin: 0; padding: 0; display: grid; gap: 0.2rem; }
  .history li { display: flex; gap: 0.5rem; align-items: center; }
  .history li.sel button.ghost { color: var(--gold-bright); }
  .trline { margin: 0 0 0.6rem; }
  .tip { margin-top: 1rem; }
  .old { margin-top: 0.8rem; padding: 0.8rem; background: rgba(0, 0, 0, 0.2); border-radius: 2px; opacity: 0.9; }
  header.sealed { padding-right: 90px; }
  .veil { display: flex; flex-wrap: wrap; align-items: center; gap: 0.6rem; margin: 0 0 0.8rem; color: var(--text-dim); font-style: italic; }
  .blurred { filter: blur(7px); user-select: none; pointer-events: none; }
  .linked { margin-top: 1.4rem; padding-top: 0.8rem; border-top: 1px solid rgba(212, 175, 85, 0.25); }
  .linked h3 { margin: 0 0 0.5rem; font-size: 1rem; color: var(--gold); }
  .linked .row { gap: 0.45rem; }
  .bookchip {
    display: inline-flex; align-items: center; padding: 0.2rem 0.65rem; text-decoration: none; font-size: 0.92rem;
    background: var(--parchment, #e8d7b0); color: var(--ink); border: 1px solid var(--gold-dim); box-shadow: 0 2px 0 rgba(0, 0, 0, 0.35);
  }
  .bookchip:hover { border-color: var(--gold-bright); transform: translateY(-1px); }
  .readok { color: #3f6b22; font-weight: 700; }
  .sealpos { position: absolute; top: 14px; right: 18px; z-index: 3; pointer-events: none; }
</style>
