-- ============================================================
-- Upgrade: the server works out the odds when a bet is placed
-- For an existing project, in this order:
--   1. Run this file. The site keeps betting through the old function.
--   2. Deploy the site build that no longer sends p_new_q_values.
--   3. A day later, once nobody has the old site open in a tab, run:
--      drop function public.place_bet(uuid, text, integer, float8[]);
-- If the old site build has to come back after step 3, run place-bet-revert.sql.
-- Fresh projects get this function from schema.sql instead.
--
-- Before this, each client sent the new q_values itself. Two people betting at
-- the same moment overwrote each other's odds, and a client could send any odds.
-- ============================================================

begin;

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

revoke execute on function public.place_bet(uuid, text, integer) from public, anon;
grant execute on function public.place_bet(uuid, text, integer) to authenticated;

commit;
