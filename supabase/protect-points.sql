-- ============================================================
-- Upgrade: points only move through the betting, selling, settling and stock functions
-- Run once in the Supabase SQL Editor for an existing project. Safe at any time:
-- neither the old nor the new site writes to these tables directly, except to add
-- a new player or a new market, which still works.
-- Fresh projects get the same rules from schema.sql, addons.sql and stocks.sql.
--
-- Before this, anyone who called the database directly could set their own points or
-- make themselves an admin, add bets without paying, reopen a market they created and
-- have it paid out twice, rig a market's pricing, and delete other people's markets
-- without signing in.
-- ============================================================

begin;

-- Profiles: a new player starts with 1000 points, and nobody edits a profile directly.
drop policy if exists "Users can update their own profile" on public.profiles;
drop policy if exists "Users can insert their own profile" on public.profiles;
create policy "Users can insert their own profile"
  on public.profiles for insert
  with check (auth.uid() = id and points_balance = 1000 and not is_admin);
revoke update, delete, truncate on public.profiles from anon, authenticated;

-- Markets: players create them, open and with the standard pricing (an extreme b makes
-- selling pay out rounding errors). Only the functions change or delete them.
drop policy if exists "Creator can update their market" on public.markets;
drop policy if exists "Authenticated users can create markets" on public.markets;
create policy "Authenticated users can create markets"
  on public.markets for insert
  with check (auth.uid() = creator_id and b = 100 and resolved_option is null);
revoke update, delete, truncate on public.markets from anon, authenticated;

-- Bets, sales and the points log: written only by the functions.
drop policy if exists "Authenticated users can insert their own bets" on public.bets;
drop policy if exists "Service role can insert transactions" on public.transactions;
revoke insert, update, delete, truncate on public.bets, public.sells, public.transactions from anon, authenticated;

-- Functions that move points need a signed-in player. _apply_stock_event pays
-- dividends without any checks, so only confirm_event may call it.
revoke execute on function public.delete_market(uuid) from public, anon;
revoke execute on function public.sell_position(uuid, text, integer) from public, anon;
revoke execute on function public.buy_stock(uuid, integer) from public, anon;
revoke execute on function public.sell_stock(uuid, integer) from public, anon;
revoke execute on function public.propose_event(uuid, text, text, float8, integer) from public, anon;
revoke execute on function public.confirm_event(uuid, integer) from public, anon;
revoke execute on function public._apply_stock_event(uuid) from public, anon, authenticated;

commit;

-- What players can still write directly. Expect two rows: adding a profile and adding a market.
select tablename, policyname, cmd, with_check
  from pg_policies
 where schemaname = 'public'
   and tablename in ('profiles', 'markets', 'bets', 'sells', 'transactions')
   and cmd <> 'SELECT'
 order by tablename;
