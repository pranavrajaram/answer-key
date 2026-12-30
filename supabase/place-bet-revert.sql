-- Brings back the old betting function for an older site build.
-- Safe at any time: it leaves the new function in place, so the new site and the
-- iMessage app keep working too.

begin;

create or replace function public.place_bet(
  p_market_id   uuid,
  p_option      text,
  p_amount      integer,
  p_new_q_values float8[]
)
returns void
language plpgsql
security definer
as $$
declare
  v_user_id    uuid := auth.uid();
  v_balance    integer;
  v_closes_at  timestamptz;
  v_resolved   text;
  v_question   text;
begin
  -- Validate market state
  select closes_at, resolved_option, question
    into v_closes_at, v_resolved, v_question
    from public.markets
   where id = p_market_id
     for update;

  if not found then
    raise exception 'Market not found';
  end if;

  if v_closes_at <= now() then
    raise exception 'Market is closed';
  end if;

  if v_resolved is not null then
    raise exception 'Market is already resolved';
  end if;

  -- Check user balance
  select points_balance into v_balance
    from public.profiles
   where id = v_user_id
     for update;

  if v_balance < p_amount then
    raise exception 'Insufficient points';
  end if;

  -- Insert bet
  insert into public.bets (market_id, user_id, option, amount)
  values (p_market_id, v_user_id, p_option, p_amount);

  -- Update market q_values
  update public.markets
     set q_values = p_new_q_values
   where id = p_market_id;

  -- Deduct points
  update public.profiles
     set points_balance = points_balance - p_amount
   where id = v_user_id;

  -- Log transaction
  insert into public.transactions (user_id, amount, reason, market_id)
  values (v_user_id, -p_amount, 'Bet on: ' || v_question, p_market_id);
end;
$$;

grant execute on function public.place_bet(uuid, text, integer, float8[]) to authenticated;

commit;
