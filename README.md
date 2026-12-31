# Noita Kirja

A shared, spoiler-free journal for a group playing Noita together: alchemy mixtures,
notes & theories, a library of found books, a Rosetta Stone for the game's alphabet,
and a fog-of-war map that each player reveals by exploring (automatically, with a small mod).

**Site:** https://akulliaa.github.io/noita-kirja/

## Features
- Username + password accounts (no email). New accounts wait for admin approval.
- Roles: **admin** (edit everything) and **reader** (read-only, can still track their own map).
- Elements & mixtures with 2+ ingredients, untested-pairs helper, merge duplicates.
- Notes (quests / theories / misc) with status, tags, images (paste a screenshot), history & restore,
  linked books.
- Library of books with a location on the map; Rosetta Stone of glyphs with confidence levels.
- No spoilers from the others' discoveries: the text of notes, quest steps, books and runic texts
  stays blurred until the player's own map covers their place (titles stay readable, alchemy is
  never hidden; a personal option and a "show anyway" button). On the map, what the others explored
  and the player didn't is blurred (its detailed tiles aren't even downloaded), and the others' pins,
  books, runic texts and quest steps only appear once the player's map covers their spot.
- A map spot, quest route, book, note or runic text opened from another tab shows in a window
  above the current page (stackable, "open in its tab" for the full page).
- Map on noitamap tiles with black fog, per-player maps, global map with a colored outline per player,
  pins, book markers, live player dots. Tiles of unexplored areas are never downloaded.
- Tracker mod for Noita (works with Entangled Worlds) that reveals the map as you play.
- One-file setup for playing together (launcher + multiplayer mod), next to the tracker mod.
- French / English interface; everything users write is machine-translated on save (editable).
- Activity feed, global search, one-click full backup (data + images).

## Architecture
- Static site (Vite + Svelte 5 + TypeScript) deployed to GitHub Pages by `.github/workflows/deploy.yml`.
- Supabase (free tier): Postgres with Row Level Security, Auth, Storage (private `images` bucket), Realtime.
- `.github/workflows/keepalive.yml` pings Supabase twice a week so the free project never pauses.
- The Supabase URL and *publishable* key in `src/lib/config.ts` are public by design; access is enforced by RLS.

## Database setup
Run each file of `supabase/migrations/` **in order** in Supabase → SQL Editor:

| File | Adds |
|---|---|
| `001_init.sql` | profiles/roles, elements, mixtures, notes, books, glyphs, pins, fog, storage, realtime |
| `002_merge_elements.sql` | merge duplicate elements |
| `003_note_history.sql` | note version history |
| `004_tracker.sql` | tracker keys, `track()` endpoint, live positions |
| `005_quiet_translations.sql` | adding translations doesn't count as an edit |
| `006_rune_locations.sql` | map position of runic texts (Rosetta Stone tab) |
| `007_quiet_tracking.sql` | lighter tracking: only writes map/position when something changed (lets the mod send every second) |
| `008_user_prefs.sql` | private per-account preferences (players hidden on the global map, map layers) |
| `009_secret_titles.sql` | hidden secret titles unlocked by the tracker (data stored encoded: no spoilers) |
| `010_backfill_secrets.sql` | optional, one-time: secret titles from areas already explored before 009 (painted areas count too) |
| `011_reads_and_runs.sql` | books read per player (auto by the tracker, button once the spot is explored) + "current run" map; new `track()` with an optional run id (re-download the mod) |
| `012_play_stats.sql` | game statistics: runs (time played, map covered), deaths and their cause (`track_death()`, re-download the mod), hourly activity for the weekly recap |
| `013_run_counters.sql` | the game's own run counters (monsters killed, gold, spells cast, kicks, damage taken) per run and per hour, for the animated weekly recap; new `track()` with an optional `p_stats` (re-download the mod) |
| `014_mod_versions.sql` | which version of the tracker mod each player downloaded (recorded by the Tracker page): "new version" notice on the site, "up to date / old tracker" on Players and Tracker |
| `015_run_time.sql` | a run's time stops at its end: removes the time counted while past games stayed open on the end screen; a run continued later (even after playing another one) stays one run (new `track()`, re-download the mod) |
| `016_note_books.sql` | books linked to a note (picked in the note editor; "notes about this book" on the book page) |

Also: Authentication → Sign In / Providers → Email → turn **Confirm email** off.
The first account created becomes admin.

## Tracker mod
Source in `mod/noita_kirja_tracker/`. Players don't copy it by hand: the **Tracker** page of the site
builds a zip containing their personal key. Requires Noita's "unsafe mods" (already needed by Entangled Worlds)
and Windows 10/11 (uses the built-in `curl.exe`, started hidden). Temp files and a log go to `%TEMP%`.

## Multiplayer setup
The **Tracker** page also offers `public/downloads/noita-multiplayer-setup.exe`: one file that installs the
launcher and the mod of our own build of [Noita Entangled Worlds](https://github.com/IntQuant/noita_entangled_worlds).
Source in `multiplayer/` (NSIS). It finds Noita (Steam or GOG), replaces an older version of the mod, writes the
launcher's language and Noita folder if it was never used, and never touches saves or existing settings.
Link that opens the page at this part: `#/tracker?multiplayer`.

New build of the mod or the launcher → raise `AI_BUILD` in its `noita_proxy/src/bookkeeping/releases.rs`, build both,
then make the new setup:
```bash
sudo apt install nsis unzip                          # once
multiplayer/build.sh ../noita_entangled_worlds       # takes the two zips from its target/ folder
```
This also writes the version, date and size into `src/lib/multiplayer.json` (shown on the page) and
`public/downloads/noita-multiplayer.json`. Commit all three. Launchers (from 1.6.8.ai.2 on) read the second file when
they start: if the version is higher than theirs, a red button downloads the setup and runs it.
All players need the same build. The setup isn't signed, so browsers and Windows show a warning.

## Development
```bash
npm install
npm run dev      # http://localhost:5173/noita-kirja/
npm run check    # type-check
npm run build
```

The old desktop app lives in `legacy/` (git-ignored, never published).
