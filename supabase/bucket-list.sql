-- ============================================================
-- Bucket List — senior-year bucket list with categories and photos
-- Run this once in the Supabase SQL Editor (Dashboard → SQL Editor).
-- Safe to re-run: tables, policies and the photo bucket are only
-- created if missing, and the list is only added if it's empty.
-- ============================================================

-- ── Tables ──────────────────────────────────────────────────

create table if not exists public.bucket_categories (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(trim(name)) > 0),
  position    float8 not null default 0,
  created_at  timestamptz not null default now()
);

create table if not exists public.bucket_items (
  id           uuid primary key default gen_random_uuid(),
  title        text not null check (length(trim(title)) > 0),
  description  text not null default '',
  category_id  uuid references public.bucket_categories(id) on delete set null,
  position     float8 not null default 0,
  done         boolean not null default false,
  done_at      timestamptz,
  done_by      uuid references public.profiles(id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table if not exists public.bucket_photos (
  id           uuid primary key default gen_random_uuid(),
  item_id      uuid not null references public.bucket_items(id) on delete cascade,
  path         text not null,
  uploaded_by  uuid references public.profiles(id) on delete set null,
  created_at   timestamptz not null default now()
);

create index if not exists bucket_photos_item_idx on public.bucket_photos (item_id, created_at);

-- ── Row Level Security: anyone signed in can view and edit the list ──

alter table public.bucket_categories enable row level security;
alter table public.bucket_items      enable row level security;
alter table public.bucket_photos     enable row level security;

drop policy if exists "Signed-in users can read bucket categories" on public.bucket_categories;
create policy "Signed-in users can read bucket categories"
  on public.bucket_categories for select to authenticated using (true);
drop policy if exists "Signed-in users can add bucket categories" on public.bucket_categories;
create policy "Signed-in users can add bucket categories"
  on public.bucket_categories for insert to authenticated with check (true);
drop policy if exists "Signed-in users can edit bucket categories" on public.bucket_categories;
create policy "Signed-in users can edit bucket categories"
  on public.bucket_categories for update to authenticated using (true);
drop policy if exists "Signed-in users can delete bucket categories" on public.bucket_categories;
create policy "Signed-in users can delete bucket categories"
  on public.bucket_categories for delete to authenticated using (true);

drop policy if exists "Signed-in users can read bucket items" on public.bucket_items;
create policy "Signed-in users can read bucket items"
  on public.bucket_items for select to authenticated using (true);
drop policy if exists "Signed-in users can add bucket items" on public.bucket_items;
create policy "Signed-in users can add bucket items"
  on public.bucket_items for insert to authenticated with check (true);
drop policy if exists "Signed-in users can edit bucket items" on public.bucket_items;
create policy "Signed-in users can edit bucket items"
  on public.bucket_items for update to authenticated using (true);

drop policy if exists "Signed-in users can read bucket photos" on public.bucket_photos;
create policy "Signed-in users can read bucket photos"
  on public.bucket_photos for select to authenticated using (true);
drop policy if exists "Signed-in users can add their own bucket photos" on public.bucket_photos;
create policy "Signed-in users can add their own bucket photos"
  on public.bucket_photos for insert to authenticated with check (auth.uid() = uploaded_by);
drop policy if exists "Uploaders can delete their bucket photos" on public.bucket_photos;
create policy "Uploaders can delete their bucket photos"
  on public.bucket_photos for delete to authenticated using (auth.uid() = uploaded_by);

-- ── Moving items between categories (one call per drag) ─────
-- updates: [{ "id": "...", "category_id": "..." | null, "position": 0 }, ...]

create or replace function public.bucket_move_items(updates jsonb)
returns void
language sql
security invoker
as $$
  update public.bucket_items b
  set category_id = nullif(u->>'category_id', '')::uuid,
      position    = (u->>'position')::float8,
      updated_at  = now()
  from jsonb_array_elements(updates) u
  where b.id = (u->>'id')::uuid
$$;

grant execute on function public.bucket_move_items(jsonb) to authenticated;

-- ── Photo storage (private; the site shows photos with expiring links) ──

insert into storage.buckets (id, name, public)
values ('bucket-list', 'bucket-list', false)
on conflict (id) do nothing;

drop policy if exists "Signed-in users can view bucket list photos" on storage.objects;
create policy "Signed-in users can view bucket list photos"
  on storage.objects for select to authenticated using (bucket_id = 'bucket-list');
drop policy if exists "Signed-in users can upload bucket list photos" on storage.objects;
create policy "Signed-in users can upload bucket list photos"
  on storage.objects for insert to authenticated with check (bucket_id = 'bucket-list');
drop policy if exists "Signed-in users can delete bucket list photos" on storage.objects;
create policy "Signed-in users can delete bucket list photos"
  on storage.objects for delete to authenticated using (bucket_id = 'bucket-list');

-- ── Starting categories and the original list ────────────────

insert into public.bucket_categories (name, position)
select * from (values ('Priority', 0::float8), ('Planned', 1::float8)) as c(name, position)
where not exists (select 1 from public.bucket_categories);

insert into public.bucket_items (title, description, position)
select * from (values
  ($t$Book flights to Michigan$t$, $t$$t$, 0::float8),
  ($t$Michigan$t$, $t$$t$, 1::float8),
  ($t$Vegas$t$, $t$$t$, 2::float8),
  ($t$JTree or Catalina island$t$, $t$$t$, 3::float8),
  ($t$Group bar crawl starting at noon$t$, $t$$t$, 4::float8),
  ($t$Alex getting play$t$, $t$$t$, 5::float8),
  ($t$Sake bomb$t$, $t$$t$, 6::float8),
  ($t$Southeast Asia trip$t$, $t$$t$, 7::float8),
  ($t$Group all nighter$t$, $t$$t$, 8::float8),
  ($t$Some sort of token/gimmick that everyone can take postgrad$t$, $t$$t$, 9::float8),
  ($t$TJ day trip$t$, $t$$t$, 10::float8),
  ($t$Hong Kong$t$, $t$$t$, 11::float8),
  ($t$Seafood boil$t$, $t$$t$, 12::float8),
  ($t$Kbbq$t$, $t$$t$, 13::float8),
  ($t$10 am-5 pm PB NFL Sunday$t$, $t$$t$, 14::float8),
  ($t$6 person hoop sesh$t$, $t$$t$, 15::float8),
  ($t$Bottomless mimosas$t$, $t$$t$, 16::float8),
  ($t$Cheers to the governor$t$, $t$$t$, 17::float8),
  ($t$Pranav cube redemption$t$, $t$$t$, 18::float8),
  ($t$NBA game$t$, $t$$t$, 19::float8),
  ($t$Picture with celebrity$t$, $t$$t$, 20::float8),
  ($t$Potato chip rock$t$, $t$$t$, 21::float8),
  ($t$Everyone surfs at least once$t$, $t$$t$, 22::float8),
  ($t$Karaoke$t$, $t$$t$, 23::float8),
  ($t$IM basketball shirt$t$, $t$$t$, 24::float8),
  ($t$Sunset cliffs$t$, $t$$t$, 25::float8),
  ($t$Grid sleepover$t$, $t$$t$, 26::float8),
  ($t$Beer Olympics$t$, $t$$t$, 27::float8),
  ($t$Multiple people black out same night$t$, $t$$t$, 28::float8),
  ($t$Ethical Olympics$t$, $t$- Split into teams of 2 run hoops pickle spike etc back to back$t$, 29::float8),
  ($t$24 Hr challenge$t$, $t$- Triathlon (completely untrained)
- Win a game of fort
- Crush 12 beers each
- Beat MC (massive fade) —> easy dub
- Out to PB and get Fred to kill
- Really up to group vibes we can switch some of these up or add more$t$, 30::float8),
  ($t$TMOD pt 3$t$, $t$$t$, 31::float8),
  ($t$9/9/9$t$, $t$$t$, 32::float8),
  ($t$Go out in LA$t$, $t$$t$, 33::float8),
  ($t$SC8 pt 2$t$, $t$$t$, 34::float8),
  ($t$50 dollar buy in poker$t$, $t$$t$, 35::float8),
  ($t$Atherv backflip$t$, $t$$t$, 36::float8),
  ($t$Malort night$t$, $t$$t$, 37::float8),
  ($t$Do an assignment without chat$t$, $t$$t$, 38::float8),
  ($t$$100 Secret Santa$t$, $t$$t$, 39::float8),
  ($t$Barona$t$, $t$$t$, 40::float8),
  ($t$Get in somewhere with a fake for love of the game$t$, $t$$t$, 41::float8),
  ($t$Dosas and mimosas$t$, $t$$t$, 42::float8),
  ($t$Nostalgia smoke sesh behind Marshall$t$, $t$$t$, 43::float8),
  ($t$Cook off$t$, $t$$t$, 44::float8),
  ($t$Strava art$t$, $t$$t$, 45::float8),
  ($t$Make and edit an actual day in the life reel (not just stories)$t$, $t$$t$, 46::float8),
  ($t$Alex cooks for us$t$, $t$$t$, 47::float8),
  ($t$San Diego half marathon/marathon (min 52 miles combined) fuck no$t$, $t$$t$, 48::float8),
  ($t$Gaslamp night out$t$, $t$$t$, 49::float8),
  ($t$Minimum 10 more pictures with all 6 of us$t$, $t$$t$, 50::float8),
  ($t$Freestyle cypher$t$, $t$$t$, 51::float8),
  ($t$Shooting range$t$, $t$$t$, 52::float8),
  ($t$$200+ CV run 😂😂😂😂$t$, $t$$t$, 53::float8),
  ($t$Sam getting play$t$, $t$$t$, 54::float8)
) as seed(title, description, position)
where not exists (select 1 from public.bucket_items);
