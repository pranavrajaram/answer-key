-- ============================================================
-- Prediction Market — Full Schema
-- Run this in the Supabase SQL Editor (Dashboard → SQL Editor)
-- ============================================================

-- ── Tables ──────────────────────────────────────────────────

create table if not exists public.profiles (
  id              uuid primary key references auth.users(id) on delete cascade,
  username        text not null,
  points_balance  integer not null default 1000,
  created_at      timestamptz not null default now()
);

create table if not exists public.markets (
  id              uuid primary key default gen_random_uuid(),
  question        text not null,
  creator_id      uuid not null references public.profiles(id) on delete cascade,
  options         text[] not null,
  q_values        float8[] not null,
  b               float8 not null default 100,
  closes_at       timestamptz not null,
  resolved_option text,
  created_at      timestamptz not null default now()
);

create table if not exists public.bets (
  id         uuid primary key default gen_random_uuid(),
  market_id  uuid not null references public.markets(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  option     text not null,
  amount     integer not null check (amount > 0),
  created_at timestamptz not null default now()
);

create table if not exists public.transactions (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  amount     integer not null,
  reason     text not null,
  market_id  uuid references public.markets(id) on delete set null,
  created_at timestamptz not null default now()
);

-- ── Row Level Security ───────────────────────────────────────

alter table public.profiles    enable row level security;
alter table public.markets     enable row level security;
alter table public.bets        enable row level security;
alter table public.transactions enable row level security;

-- profiles
create policy "Anyone can read profiles"
  on public.profiles for select using (true);

create policy "Users can insert their own profile"
  on public.profiles for insert with check (auth.uid() = id and points_balance = 1000);

revoke update, delete, truncate on public.profiles from anon, authenticated;

-- markets
create policy "Anyone can read markets"
  on public.markets for select using (true);

create policy "Authenticated users can create markets"
  on public.markets for insert with check (auth.uid() = creator_id and b = 100 and resolved_option is null);

-- Only the functions change or delete a market.
revoke update, delete, truncate on public.markets from anon, authenticated;

-- bets
create policy "Anyone can read bets"
  on public.bets for select using (true);


-- transactions
create policy "Users can read their own transactions"
  on public.transactions for select using (auth.uid() = user_id);

-- Bets and the points log are written only by the functions below.
revoke insert, update, delete, truncate on public.bets, public.transactions from anon, authenticated;

-- ── RPC: place_bet ──────────────────────────────────────────
-- Atomically: insert bet, update q_values, deduct points, log transaction

create or replace function public.place_bet(
  p_market_id uuid,
  p_option    text,
  p_amount    integer
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_market  public.markets%rowtype;
  v_index   integer;
  v_balance integer;
begin
  if v_user_id is null then
    raise exception 'Sign in to bet';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'Bet at least 1 point';
  end if;

  -- The row lock makes simultaneous bets on one market take turns.
  select * into v_market from public.markets where id = p_market_id for update;

  if not found then
    raise exception 'Market not found';
  end if;

  if v_market.resolved_option is not null then
    raise exception 'Market is already resolved';
  end if;

  if v_market.closes_at <= now() then
    raise exception 'Market is closed';
  end if;

  v_index := array_position(v_market.options, p_option);
  if v_index is null then
    raise exception 'Invalid option';
  end if;

  select points_balance into v_balance
    from public.profiles
   where id = v_user_id
     for update;

  if not found then
    raise exception 'Profile not found';
  end if;

  if v_balance < p_amount then
    raise exception 'Insufficient points';
  end if;

  insert into public.bets (market_id, user_id, option, amount)
  values (p_market_id, v_user_id, p_option, p_amount);

  update public.markets
     set q_values[v_index] = q_values[v_index] + p_amount
   where id = p_market_id;

  update public.profiles
     set points_balance = points_balance - p_amount
   where id = v_user_id;

  insert into public.transactions (user_id, amount, reason, market_id)
  values (v_user_id, -p_amount, 'Bet on: ' || v_market.question, p_market_id);
end;
$$;

-- ── RPC: resolve_market ─────────────────────────────────────
-- Atomically: set resolved_option, split the pot by shares still held, log transactions.
-- Reads the sells table from addons.sql.

create or replace function public.resolve_market(
  p_market_id      uuid,
  p_winning_option text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_market public.markets%rowtype;
  v_pot    numeric;
  v_winner record;
begin
  -- Any signed-in player may resolve an unresolved market.
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into v_market from public.markets where id = p_market_id for update;

  if not found then
    raise exception 'Market not found';
  end if;

  if v_market.resolved_option is not null then
    raise exception 'Market already resolved';
  end if;

  if p_winning_option is null or array_position(v_market.options, p_winning_option) is null then
    raise exception 'Invalid winning option';
  end if;

  update public.markets
     set resolved_option = p_winning_option
   where id = p_market_id;

  -- Sellers already took their proceeds out of the pot.
  select coalesce((select sum(amount) from public.bets where market_id = p_market_id), 0)
       - coalesce((select sum(proceeds) from public.sells where market_id = p_market_id), 0)
    into v_pot;

  -- Split the pot by shares still held; sold shares no longer count. Everyone gets
  -- their whole points, and the leftover points go to the largest remainders, so the
  -- payouts always add up to the pot.
  for v_winner in
    with held as (
      select user_id, sum(shares) as shares
        from (
          select user_id, amount as shares from public.bets
           where market_id = p_market_id and option = p_winning_option
          union all
          select user_id, -shares from public.sells
           where market_id = p_market_id and option = p_winning_option
        ) moves
       group by user_id
      having sum(shares) > 0
    ), split as (
      select user_id,
             div(v_pot * shares, sum(shares) over ()) as whole,
             mod(v_pot * shares, sum(shares) over ()) as remainder
        from held
    ), ranked as (
      select user_id, whole, sum(whole) over () as handed_out,
             row_number() over (order by remainder desc, user_id) as place
        from split
    )
    select user_id, (whole + case when place <= v_pot - handed_out then 1 else 0 end)::integer as payout
      from ranked
     order by user_id
  loop
    update public.profiles
       set points_balance = points_balance + v_winner.payout
     where id = v_winner.user_id;

    insert into public.transactions (user_id, amount, reason, market_id)
    values (v_winner.user_id, v_winner.payout, 'Won market: ' || v_market.question, p_market_id);
  end loop;
end;
$$;

-- ── RPC: market_payouts ─────────────────────────────────────
-- What each winner of a settled market was actually paid. Players can only read
-- their own transactions, so this shares just the payouts.

create or replace function public.market_payouts(p_market_id uuid)
returns table (user_id uuid, username text, payout bigint)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select t.user_id, p.username, sum(t.amount)
    from public.transactions t
    join public.profiles p on p.id = t.user_id
   where t.market_id = p_market_id
     and t.reason like 'Won market:%'
   group by t.user_id, p.username
   order by sum(t.amount) desc, p.username
$$;

-- Grant execute to authenticated users
revoke execute on function public.resolve_market(uuid, text) from public;
revoke execute on function public.resolve_market(uuid, text) from anon;
revoke execute on function public.place_bet(uuid, text, integer) from public, anon;
grant execute on function public.place_bet(uuid, text, integer) to authenticated;
grant execute on function public.resolve_market(uuid, text) to authenticated;
revoke execute on function public.market_payouts(uuid) from public, anon;
grant execute on function public.market_payouts(uuid) to authenticated;
