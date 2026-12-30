-- ============================================================
-- Upgrade: sold shares no longer pay out when a market settles
-- Run once in the Supabase SQL Editor for an existing project. Safe at any time:
-- the current site keeps working. Markets that are already settled don't change.
-- To undo it, run allow-anyone-resolve.sql.
-- Fresh projects get this function from schema.sql instead.
--
-- Before this, a player could sell a position, keep the proceeds, and still be
-- paid for those shares at the end. Rounding could also pay out a point more or
-- less than the pot.
-- ============================================================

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

revoke execute on function public.resolve_market(uuid, text) from public, anon;
grant execute on function public.resolve_market(uuid, text) to authenticated;
revoke execute on function public.market_payouts(uuid) from public, anon;
grant execute on function public.market_payouts(uuid) to authenticated;
