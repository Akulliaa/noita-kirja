-- ============================================================================
-- Noita Kirja — 016 books linked to a note
-- Run in Supabase: SQL Editor → New query → paste → Run.
--
-- A note (quest, theory, misc) can point to books of the library. The note page
-- lists them, the book page lists the notes that point to it, and a note linked
-- to a book the player hasn't discovered stays blurred like the book.
-- Ids of deleted books are simply ignored by the site.
-- ============================================================================

alter table public.notes add column if not exists book_ids uuid[] not null default '{}';

-- "Notes about this book": quick lookup by book id.
create index if not exists notes_book_ids_idx on public.notes using gin (book_ids);
