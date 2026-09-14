-- Apply once to an existing database after stocks.sql, before deploying the app.
-- No existing balances or holdings are rewritten.
begin;

create or replace function public.stock_buy_cost(base float8, slope float8, s integer, n integer)
returns float8 language sql immutable as $$
  select base * n + (slope * n * (2.0 * s + n)) / 2.0
$$;

create or replace function public.stock_sell_proceeds(base float8, slope float8, s integer, n integer)
returns float8 language sql immutable as $$
  select base * n + (slope * n * (2.0 * s - n)) / 2.0
$$;

create or replace function public.buy_stock(p_stock_id uuid, p_shares integer)
returns integer
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_base float8; v_slope float8; v_out integer; v_tradable boolean;
  v_ticker text;
  v_raw float8; v_cost integer; v_fee integer; v_total integer;
  v_balance integer; v_new_out integer; v_time timestamptz;
begin
  if v_user_id is null then raise exception 'Sign in to trade'; end if;
  if p_shares is null or p_shares <= 0 then raise exception 'Shares must be positive'; end if;

  select base_price, slope, shares_outstanding, tradable, ticker
    into v_base, v_slope, v_out, v_tradable, v_ticker
    from public.stocks where id = p_stock_id for update;
  if not found then raise exception 'Stock not found'; end if;
  if not v_tradable then raise exception 'This stock is not tradable'; end if;

  v_raw  := public.stock_buy_cost(v_base, v_slope, v_out, p_shares);
  v_cost := ceil(v_raw);
  v_fee  := round((v_raw * 100 / 10000)::numeric);   -- 1% fee
  v_total := v_cost + v_fee;

  select points_balance into v_balance from public.profiles where id = v_user_id for update;
  if not found then raise exception 'Profile not found'; end if;
  if v_balance < v_total then raise exception 'Insufficient points'; end if;

  v_time := clock_timestamp();
  v_new_out := v_out + p_shares;

  update public.profiles set points_balance = points_balance - v_total where id = v_user_id;
  update public.stocks
     set shares_outstanding = v_new_out, treasury = treasury + v_fee
   where id = p_stock_id;

  insert into public.stock_holdings (stock_id, user_id, shares)
  values (p_stock_id, v_user_id, p_shares)
  on conflict (stock_id, user_id) do update set shares = stock_holdings.shares + p_shares;

  insert into public.stock_trades (stock_id, user_id, side, shares, cost, fee, spot_after, created_at)
  values (p_stock_id, v_user_id, 'buy', p_shares, v_total, v_fee, v_base + v_slope * v_new_out, v_time);

  insert into public.transactions (user_id, amount, reason, created_at)
  values (v_user_id, -v_total, 'Bought ' || p_shares || ' shares of $' || v_ticker, v_time);

  return v_total;
end;
$$;

create or replace function public.sell_stock(p_stock_id uuid, p_shares integer)
returns integer
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_base float8; v_slope float8; v_out integer; v_tradable boolean;
  v_ticker text;
  v_held integer; v_raw float8; v_proceeds integer; v_fee integer; v_net integer;
  v_new_out integer; v_time timestamptz;
begin
  if v_user_id is null then raise exception 'Sign in to trade'; end if;
  if p_shares is null or p_shares <= 0 then raise exception 'Shares must be positive'; end if;

  select base_price, slope, shares_outstanding, tradable, ticker
    into v_base, v_slope, v_out, v_tradable, v_ticker
    from public.stocks where id = p_stock_id for update;
  if not found then raise exception 'Stock not found'; end if;
  if not v_tradable then raise exception 'This stock is not tradable'; end if;

  select shares into v_held from public.stock_holdings
   where stock_id = p_stock_id and user_id = v_user_id for update;
  if coalesce(v_held, 0) < p_shares then
    raise exception 'You only hold % shares', coalesce(v_held, 0);
  end if;

  if p_shares > v_out then raise exception 'Stock supply is inconsistent'; end if;

  v_raw := greatest(0, public.stock_sell_proceeds(v_base, v_slope, v_out, p_shares));
  v_proceeds := floor(v_raw);
  v_fee := round((v_raw * 100 / 10000)::numeric);   -- 1% fee
  v_net := greatest(0, v_proceeds - v_fee);
  v_time := clock_timestamp();
  v_new_out := v_out - p_shares;

  update public.profiles set points_balance = points_balance + v_net where id = v_user_id;
  update public.stocks
     set shares_outstanding = v_new_out, treasury = treasury + v_fee
   where id = p_stock_id;
  update public.stock_holdings set shares = shares - p_shares
   where stock_id = p_stock_id and user_id = v_user_id;

  insert into public.stock_trades (stock_id, user_id, side, shares, cost, fee, spot_after, created_at)
  values (p_stock_id, v_user_id, 'sell', p_shares, v_net, v_fee, v_base + v_slope * v_new_out, v_time);

  insert into public.transactions (user_id, amount, reason, created_at)
  values (v_user_id, v_net, 'Sold ' || p_shares || ' shares of $' || v_ticker, v_time);

  return v_net;
end;
$$;

create or replace function public.propose_event(
  p_stock_id uuid, p_type text, p_label text,
  p_multiplier float8, p_dividend integer
)
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_recent integer;
  v_event_id uuid;
begin
  if v_user_id is null then raise exception 'Sign in to propose an event'; end if;
  if not exists (select 1 from public.stocks where id = p_stock_id) then
    raise exception 'Stock not found';
  end if;

  -- Rate limit: max 5 pending proposals per user per stock per day
  select count(*) into v_recent from public.stock_events
   where stock_id = p_stock_id and proposed_by = v_user_id
     and created_at > now() - interval '1 day';
  if v_recent >= 5 then raise exception 'Too many event proposals today'; end if;

  insert into public.stock_events (stock_id, proposed_by, type, label, multiplier, dividend_per_share)
  values (p_stock_id, v_user_id, p_type, p_label,
          coalesce(p_multiplier, 1), coalesce(p_dividend, 0))
  returning id into v_event_id;

  -- Proposer's own confirming vote
  insert into public.stock_event_confirmations (event_id, user_id, vote)
  values (v_event_id, v_user_id, 1);

  return v_event_id;
end;
$$;

create or replace function public._apply_stock_event(p_event_id uuid)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_stock_id uuid; v_mult float8; v_dps integer; v_status text; v_label text;
  v_ticker text; v_treasury integer; v_out integer;
  v_total_div bigint; v_factor float8; v_paid integer := 0;
  v_holder record; v_payout integer; v_time timestamptz;
begin
  select e.stock_id, e.multiplier, e.dividend_per_share, e.status, e.label,
         s.ticker, s.treasury, s.shares_outstanding
    into v_stock_id, v_mult, v_dps, v_status, v_label, v_ticker, v_treasury, v_out
    from public.stock_events e join public.stocks s on s.id = e.stock_id
   where e.id = p_event_id for update;
  if v_status <> 'pending' then return; end if;
  v_time := clock_timestamp();

  -- Price shock
  if v_mult <> 1 then
    update public.stocks set base_price = base_price * v_mult where id = v_stock_id;
  end if;

  -- Dividend, funded from treasury (scaled down if treasury can't cover it)
  if v_dps > 0 and v_out > 0 and v_treasury > 0 then
    v_total_div := v_dps::bigint * v_out;
    v_factor := least(1, v_treasury::float8 / v_total_div);
    for v_holder in
      select user_id, shares from public.stock_holdings
       where stock_id = v_stock_id and shares > 0 order by user_id
    loop
      v_payout := floor(v_holder.shares::bigint * v_dps * v_factor);
      if v_payout > 0 then
        update public.profiles set points_balance = points_balance + v_payout
         where id = v_holder.user_id;
        insert into public.transactions (user_id, amount, reason, created_at)
        values (v_holder.user_id, v_payout, 'Dividend from $' || v_ticker || ': ' || v_label, v_time);
        v_paid := v_paid + v_payout;
      end if;
    end loop;
    update public.stocks set treasury = treasury - v_paid where id = v_stock_id;
  end if;

  update public.stock_events set status = 'applied', applied_at = v_time where id = p_event_id;
end;
$$;

create or replace function public.confirm_event(p_event_id uuid, p_vote integer)
returns text
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_status text; v_confirms integer; v_is_admin boolean;
begin
  if v_user_id is null then raise exception 'Sign in to vote'; end if;
  if p_vote is null or p_vote not in (-1, 1) then raise exception 'Invalid vote'; end if;
  select status into v_status from public.stock_events where id = p_event_id for update;
  if not found then raise exception 'Event not found'; end if;
  if v_status <> 'pending' then return v_status; end if;

  insert into public.stock_event_confirmations (event_id, user_id, vote)
  values (p_event_id, v_user_id, case when p_vote < 0 then -1 else 1 end)
  on conflict (event_id, user_id) do update set vote = excluded.vote;

  select is_admin into v_is_admin from public.profiles where id = v_user_id;

  select count(*) into v_confirms from public.stock_event_confirmations
   where event_id = p_event_id and vote = 1;

  if (v_is_admin and p_vote > 0) or v_confirms >= 2 then
    perform public._apply_stock_event(p_event_id);
    return 'applied';
  end if;

  return 'pending';
end;
$$;

-- Internal functions must never be exposed as callable RPCs.
revoke all on function public._apply_stock_event(uuid) from public, anon, authenticated;
revoke all on function public.create_stock_for_profile() from public, anon, authenticated;
revoke all on function public.buy_stock(uuid, integer) from public, anon;
revoke all on function public.sell_stock(uuid, integer) from public, anon;
revoke all on function public.propose_event(uuid, text, text, float8, integer) from public, anon;
revoke all on function public.confirm_event(uuid, integer) from public, anon;

-- Keep cash/admin fields and the point ledger under server control.
revoke insert, update on public.profiles from public, anon, authenticated;
grant insert (id, username, points_balance) on public.profiles to authenticated;
drop policy if exists "Users can insert their own profile" on public.profiles;
create policy "Users can insert their own profile" on public.profiles for insert
  with check (auth.uid() = id and points_balance = 1000 and not is_admin);
grant update (username) on public.profiles to authenticated;
revoke insert, update, delete on public.transactions from public, anon, authenticated;
drop policy if exists "Service role can insert transactions" on public.transactions;

-- Prediction markets share this wallet. Keep their mutations behind RPCs too.
revoke insert, update, delete on public.bets from public, anon, authenticated;
revoke update, delete on public.markets from public, anon, authenticated;
revoke all on function public.place_bet(uuid, text, integer, float8[]) from public, anon;
revoke all on function public.resolve_market(uuid, text) from public, anon;
revoke all on function public.sell_position(uuid, text, integer) from public, anon;
revoke all on function public.delete_market(uuid) from public, anon;

-- Stats need all players' cash movements, but not private transaction text.
create or replace function public.get_stats_transactions()
returns table (id uuid, user_id uuid, amount integer, created_at timestamptz, is_market_win boolean)
language sql stable security definer
set search_path = public, pg_temp
as $$
  select t.id, t.user_id, t.amount, t.created_at, t.reason like 'Won market:%'
  from public.transactions t
  where auth.uid() is not null
$$;
revoke all on function public.get_stats_transactions() from public, anon;
grant execute on function public.get_stats_transactions() to authenticated;

commit;
