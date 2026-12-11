-- ============================================================
-- Hoops — pickup basketball games for Elo + RAPM rankings
-- Run this once in the Supabase SQL Editor (Dashboard → SQL Editor).
-- Ratings are not stored: the app replays every game in order and
-- computes Elo and RAPM on the fly, so editing or deleting a game
-- automatically fixes everyone's numbers.
-- ============================================================

create table if not exists public.hoops_games (
  id          uuid primary key default gen_random_uuid(),
  team_a      text[] not null,
  team_b      text[] not null,
  score_a     integer not null check (score_a >= 0),
  score_b     integer not null check (score_b >= 0),
  played_at   timestamptz not null default now(),
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  constraint hoops_teams_not_empty check (cardinality(team_a) > 0 and cardinality(team_b) > 0),
  constraint hoops_no_tie check (score_a <> score_b),
  constraint hoops_no_overlap check (not (team_a && team_b))
);

create index if not exists hoops_games_played_at_idx on public.hoops_games (played_at, created_at);

alter table public.hoops_games enable row level security;

drop policy if exists "Anyone can read hoops games" on public.hoops_games;
create policy "Anyone can read hoops games"
  on public.hoops_games for select using (true);

drop policy if exists "Authenticated users can log hoops games" on public.hoops_games;
create policy "Authenticated users can log hoops games"
  on public.hoops_games for insert with check (auth.uid() = created_by);

drop policy if exists "Users can delete hoops games they logged" on public.hoops_games;
create policy "Users can delete hoops games they logged"
  on public.hoops_games for delete using (auth.uid() = created_by);

-- ── The first four games, in the order they were played ──────
-- Only inserted if the table is empty, so re-running is safe.
insert into public.hoops_games (team_a, team_b, score_a, score_b, played_at)
select * from (values
  (array['Zubin','Alex'],    array['Abhinav','Pranav'], 11, 6, now() - interval '4 minutes'),
  (array['Zubin','Pranav'],  array['Alex','Abhinav'],   11, 3, now() - interval '3 minutes'),
  (array['Zubin','Abhinav'], array['Alex','Pranav'],    11, 7, now() - interval '2 minutes'),
  (array['Zubin','Alex'],    array['Abhinav','Pranav'], 11, 9, now() - interval '1 minute')
) as seed(team_a, team_b, score_a, score_b, played_at)
where not exists (select 1 from public.hoops_games);
