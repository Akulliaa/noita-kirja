// Player titles earned from contributions. Edit names / thresholds / weights freely.
import type { Lang, Mixture } from './types';

export interface Contrib { notes: number; books: number; mixtures: number; runes: number; pins: number }

/** Points for each kind of contribution. */
export const WEIGHTS: Contrib = { notes: 3, books: 5, mixtures: 1, runes: 2, pins: 1 };

export const RANKS: { min: number; icon: string; name: Record<Lang, string> }[] = [
  { min: 0, icon: '🕯️', name: { fr: 'Vagabond', en: 'Wanderer' } },
  { min: 5, icon: '📜', name: { fr: 'Apprenti', en: 'Apprentice' } },
  { min: 15, icon: '🔍', name: { fr: 'Chercheur', en: 'Seeker' } },
  { min: 35, icon: '⚗️', name: { fr: 'Alchimiste', en: 'Alchemist' } },
  { min: 70, icon: '📚', name: { fr: 'Érudit', en: 'Scholar' } },
  { min: 120, icon: '🗝️', name: { fr: 'Archiviste', en: 'Archivist' } },
  { min: 200, icon: '🔮', name: { fr: 'Sage', en: 'Sage' } },
  { min: 320, icon: '✨', name: { fr: 'Archimage', en: 'Archmage' } },
];

const dayOf = (iso: string) => new Date(iso).toLocaleDateString('en-CA'); // local YYYY-MM-DD

/** Distinct calendar days among these dates. */
export const activeDays = (dates: string[]) => new Set(dates.map(dayOf)).size;

export function points(c: Contrib): number {
  const p = (Object.keys(WEIGHTS) as (keyof Contrib)[]).reduce((s, k) => s + c[k] * WEIGHTS[k], 0);
  return Math.round(p * 10) / 10;
}

// ---------------------------------------------------------------------------
// Alchemy score: a mix that does something is worth more than one that does nothing,
// and each extra ingredient multiplies its value.
// ---------------------------------------------------------------------------
export const MIX_FAIL = 0.2;     // mix with no reaction (or no result recorded yet)
export const MIX_SUCCESS = 1;    // mix that gives something
export const MIX_PER_EXTRA = 1.2; // ×1.2 for 3 ingredients, ×1.44 for 4…
/** Alchemist steps, as a share of the possible score (see alchemyGoal). */
export const ALCH_STEPS = [0.07, 0.22, 0.5];

const mixSize = (n: number) => MIX_PER_EXTRA ** Math.max(0, n - 2);
export const mixScore = (m: Mixture) => (m.result_id && !m.no_reaction ? MIX_SUCCESS : MIX_FAIL) * mixSize(m.ingredients.length);
export const alchemyScore = (mixes: Mixture[]) => Math.round(mixes.reduce((s, m) => s + mixScore(m), 0) * 10) / 10;

const choose = (n: number, k: number) => { let r = 1; for (let i = 0; i < k; i++) r = (r * (n - i)) / (i + 1); return n < k ? 0 : r; };
/**
 * Possible score: every 2-element combination of the elements found so far
 * (3+ element mixes still score, they just aren't part of the target),
 * counted at the "does nothing" value (nobody knows how many really react).
 * Grows each time a new element is added.
 */
export const alchemyGoal = (elements: number) =>
  Math.max(1, Math.round(choose(elements, 2) * MIX_FAIL));

/** Current rank, next rank (if any) and progress 0..1 towards it. */
export function rankOf(pts: number) {
  let i = 0;
  while (i + 1 < RANKS.length && pts >= RANKS[i + 1].min) i++;
  const cur = RANKS[i], next = RANKS[i + 1] ?? null;
  const progress = next ? (pts - cur.min) / (next.min - cur.min) : 1;
  return { cur, next, progress };
}

// ---------------------------------------------------------------------------
// Special titles: unlocked by doing one specific thing, each with 3 levels.
// ---------------------------------------------------------------------------
export interface Stats extends Contrib {
  explored: number;  // % of the whole map
  days: number;      // distinct days with at least one contribution (can't be rushed)
  confirmed: number; // own notes an admin marked confirmed / done (needs someone else's approval)
  alchemyGoal: number; // possible alchemy score with the elements known so far
}

export interface Title {
  id: string;
  stat: keyof Stats;
  icon: string;
  what: Record<Lang, string>; // what is counted, e.g. "mixtures recorded"
  tiers: { n: number; name: Record<Lang, string> }[];
  /** when set, tier n is a share of this stat (e.g. 0.1 = 10 % of the alchemy goal) */
  relativeTo?: keyof Stats;
}

export const TITLES: Title[] = [
  { id: 'alchemist', stat: 'mixtures', icon: '⚗️', what: { fr: 'points d\'alchimie', en: 'alchemy points' }, relativeTo: 'alchemyGoal', tiers: [
    { n: ALCH_STEPS[0], name: { fr: 'Apprenti alchimiste', en: 'Apprentice alchemist' } },
    { n: ALCH_STEPS[1], name: { fr: 'Alchimiste', en: 'Alchemist' } },
    { n: ALCH_STEPS[2], name: { fr: 'Grand alchimiste', en: 'Grand alchemist' } } ] },
  { id: 'explorer', stat: 'explored', icon: '🧭', what: { fr: '% de la carte explorée', en: '% of the map explored' }, tiers: [
    { n: 0.5, name: { fr: 'Éclaireur', en: 'Scout' } },
    { n: 2, name: { fr: 'Explorateur', en: 'Explorer' } },
    { n: 5, name: { fr: 'Grand explorateur', en: 'Pathfinder' } } ] },
  { id: 'librarian', stat: 'books', icon: '📚', what: { fr: 'livres trouvés', en: 'books found' }, tiers: [
    { n: 1, name: { fr: 'Lecteur', en: 'Reader' } },
    { n: 5, name: { fr: 'Bibliothécaire', en: 'Librarian' } },
    { n: 15, name: { fr: 'Gardien des livres', en: 'Keeper of books' } } ] },
  { id: 'scribe', stat: 'notes', icon: '🪶', what: { fr: 'notes écrites', en: 'notes written' }, tiers: [
    { n: 3, name: { fr: 'Scribe', en: 'Scribe' } },
    { n: 10, name: { fr: 'Chroniqueur', en: 'Chronicler' } },
    { n: 30, name: { fr: 'Historien', en: 'Loremaster' } } ] },
  { id: 'runes', stat: 'runes', icon: '🔣', what: { fr: 'textes runiques ajoutés', en: 'runic texts added' }, tiers: [
    { n: 1, name: { fr: 'Déchiffreur', en: 'Decipherer' } },
    { n: 5, name: { fr: 'Runologue', en: 'Runologist' } },
    { n: 15, name: { fr: 'Maître des runes', en: 'Rune master' } } ] },
  { id: 'cartographer', stat: 'pins', icon: '📍', what: { fr: 'repères posés', en: 'pins placed' }, tiers: [
    { n: 5, name: { fr: 'Arpenteur', en: 'Surveyor' } },
    { n: 20, name: { fr: 'Cartographe', en: 'Cartographer' } },
    { n: 50, name: { fr: 'Maître cartographe', en: 'Master cartographer' } } ] },
  { id: 'faithful', stat: 'days', icon: '⏳', what: { fr: 'jours différents de contribution', en: 'different days contributing' }, tiers: [
    { n: 3, name: { fr: 'Habitué', en: 'Regular' } },
    { n: 15, name: { fr: 'Fidèle', en: 'Faithful' } },
    { n: 50, name: { fr: 'Pilier du grimoire', en: 'Pillar of the grimoire' } } ] },
  { id: 'savant', stat: 'confirmed', icon: '✅', what: { fr: 'notes confirmées par un admin', en: 'notes confirmed by an admin' }, tiers: [
    { n: 1, name: { fr: 'Découvreur', en: 'Discoverer' } },
    { n: 5, name: { fr: 'Savant', en: 'Savant' } },
    { n: 15, name: { fr: 'Oracle', en: 'Oracle' } } ] },
];

/** Level reached (0 = locked, 1..3), the current and next tier, and the counted value. */
export function titleLevel(title: Title, s: Stats) {
  const value = s[title.stat];
  const k = title.relativeTo ? s[title.relativeTo] : 1;
  const tiers = title.tiers.map((t) => ({ ...t, n: title.relativeTo ? Math.max(1, Math.round(t.n * k)) : t.n }));
  let level = 0;
  while (level < tiers.length && value >= tiers[level].n) level++;
  return { level, value, cur: level ? tiers[level - 1] : null, next: tiers[level] ?? null };
}
