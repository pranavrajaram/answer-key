-- Run after stock-audit-fixes.sql. Test locally before deployment.
-- Existing markets retain pooled payouts; new markets use one-point outcome shares.
begin;

alter table public.markets add column if not exists accounting_version integer not null default 1;
alter table public.markets alter column accounting_version set default 2;
alter table public.markets add column if not exists valuation_started_at timestamptz not null default now();
alter table public.markets add column if not exists resolved_at timestamptz;
alter table public.markets add column if not exists cancelled_at timestamptz;
alter table public.bets add column if not exists shares integer;
update public.bets set shares=amount where shares is null;
alter table public.bets alter column shares set not null;
alter table public.bets add column if not exists q_after float8[];
alter table public.sells add column if not exists q_after float8[];

create or replace function public.lmsr_cost(q float8[], b float8)
returns float8 language sql immutable as $$
  select m + b * ln((select sum(case when (x-m)/b < -700 then 0 else exp((x-m)/b) end) from unnest(q) x))
  from (select max(x) m from unnest(q) x) highest
$$;

-- Validate creation in the database; clients cannot choose a resolved market or old rules.
create or replace function public.validate_prediction_market()
returns trigger language plpgsql set search_path=public,pg_temp as $$
begin
  if array_ndims(new.options)<>1 or array_lower(new.options,1)<>1
     or array_ndims(new.q_values)<>1 or array_lower(new.q_values,1)<>1
     or cardinality(new.options) not between 2 and 6
     or cardinality(new.q_values) <> cardinality(new.options)
     or new.b is null or new.b < 1 or new.b > 10000
     or exists(select 1 from unnest(new.q_values) q where q is null or not(q between -1000000 and 1000000))
     or exists(select 1 from unnest(new.options) o where o is null or length(trim(o))=0)
     or (select count(distinct o) from unnest(new.options) o) <> cardinality(new.options)
     or new.closes_at <= clock_timestamp() then
    raise exception 'Invalid market options, prices or closing time';
  end if;
  new.accounting_version := 2;
  new.resolved_option := null; new.resolved_at := null; new.cancelled_at := null;
  new.created_at := clock_timestamp(); new.valuation_started_at := new.created_at;
  return new;
end $$;
drop trigger if exists validate_prediction_market on public.markets;
create trigger validate_prediction_market before insert on public.markets
for each row execute function public.validate_prediction_market();

-- Old clients must refresh rather than silently submitting a different trade.
create or replace function public.place_bet(p_market_id uuid,p_option text,p_amount integer,p_new_q_values float8[])
returns void language plpgsql as $$ begin
  raise exception 'Trading has changed. Refresh the page to buy outcome shares.';
end $$;

create or replace function public.buy_prediction(p_market_id uuid,p_option text,p_shares integer)
returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare
  u uuid := auth.uid(); m public.markets%rowtype; i integer;
  q float8[]; cost integer; balance integer; ts timestamptz;
begin
  if u is null then raise exception 'Sign in to trade'; end if;
  -- Whole outcome shares; cap each request to avoid integer overflow and abusive sizes.
  if p_shares is null or p_shares not between 1 and 1000000 then raise exception 'Choose 1 to 1000000 whole shares'; end if;
  select * into m from public.markets where id=p_market_id for update;
  if not found then raise exception 'Market not found'; end if;
  if m.accounting_version<>2 then raise exception 'This legacy pool is awaiting settlement; new trades are disabled'; end if;
  if m.resolved_option is not null or m.cancelled_at is not null or m.closes_at<=clock_timestamp() then raise exception 'Market is closed'; end if;
  i := array_position(m.options,p_option);
  if i is null then raise exception 'Invalid option'; end if;
  q := m.q_values; q[i] := q[i]+p_shares;
  cost := greatest(1,ceil(public.lmsr_cost(q,m.b)-public.lmsr_cost(m.q_values,m.b)));
  select points_balance into balance from public.profiles where id=u for update;
  if not found then raise exception 'Profile not found'; end if;
  if balance<cost then raise exception 'Insufficient points'; end if;
  ts := clock_timestamp();
  update public.profiles set points_balance=points_balance-cost where id=u;
  update public.markets set q_values=q where id=m.id;
  insert into public.bets(market_id,user_id,option,amount,shares,q_after,created_at)
    values(m.id,u,p_option,cost,p_shares,q,ts);
  insert into public.transactions(user_id,amount,reason,market_id,created_at)
    values(u,-cost,'Bought prediction: '||m.question,m.id,ts);
  return cost;
end $$;

create or replace function public.sell_position(p_market_id uuid,p_option text,p_shares integer)
returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare
  u uuid:=auth.uid(); m public.markets%rowtype; i integer; held bigint;
  q float8[]; proceeds integer; ts timestamptz;
begin
  if u is null then raise exception 'Sign in to trade'; end if;
  if p_shares is null or p_shares not between 1 and 1000000 then raise exception 'Choose 1 to 1000000 whole shares'; end if;
  select * into m from public.markets where id=p_market_id for update;
  if not found then raise exception 'Market not found'; end if;
  if m.accounting_version<>2 then raise exception 'This legacy pool is awaiting settlement; new trades are disabled'; end if;
  if m.resolved_option is not null or m.cancelled_at is not null or m.closes_at<=clock_timestamp() then raise exception 'Market is closed'; end if;
  i:=array_position(m.options,p_option);
  if i is null then raise exception 'Invalid option'; end if;
  select coalesce((select sum(shares) from public.bets where market_id=m.id and user_id=u and option=p_option),0)
    -coalesce((select sum(shares) from public.sells where market_id=m.id and user_id=u and option=p_option),0) into held;
  if held<p_shares then raise exception 'You only hold % shares',held; end if;
  q:=m.q_values; q[i]:=q[i]-p_shares;
  proceeds:=greatest(0,floor(public.lmsr_cost(m.q_values,m.b)-public.lmsr_cost(q,m.b)));
  ts:=clock_timestamp();
  update public.profiles set points_balance=points_balance+proceeds where id=u;
  update public.markets set q_values=q where id=m.id;
  insert into public.sells(market_id,user_id,option,shares,proceeds,q_after,created_at)
    values(m.id,u,p_option,p_shares,proceeds,q,ts);
  insert into public.transactions(user_id,amount,reason,market_id,created_at)
    values(u,proceeds,'Sold position: '||p_option||' - '||m.question,m.id,ts);
  return proceeds;
end $$;

-- One row per current claim. Used for both settlement and cancellation.
create or replace function public.prediction_claims(p_market_id uuid)
returns table(user_id uuid,option text,shares bigint)
language sql stable set search_path=public,pg_temp as $$
  select t.user_id,t.option,sum(t.shares)::bigint from (
    select b.user_id,b.option,b.shares::bigint from public.bets b where b.market_id=p_market_id
    union all
    select s.user_id,s.option,-s.shares::bigint from public.sells s where s.market_id=p_market_id
  ) t group by t.user_id,t.option having sum(t.shares)>0
$$;

create or replace function public.resolve_market(p_market_id uuid,p_winning_option text)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare
  u uuid:=auth.uid(); m public.markets%rowtype; claim record;
  pool bigint; winning bigint; payout integer; ts timestamptz;
begin
  if u is null then raise exception 'Sign in to resolve'; end if;
  select * into m from public.markets where id=p_market_id for update;
  if not found then raise exception 'Market not found'; end if;
  if m.creator_id<>u then raise exception 'Only the creator can resolve this market'; end if;
  if m.resolved_option is not null or m.cancelled_at is not null then raise exception 'Market already settled'; end if;
  if p_winning_option is null or not(p_winning_option=any(m.options)) then raise exception 'Invalid winning option'; end if;
  select greatest(0,coalesce((select sum(amount) from public.bets where market_id=m.id),0)
     -coalesce((select sum(proceeds) from public.sells where market_id=m.id),0)) into pool;
  select coalesce(sum(shares),0) into winning from public.prediction_claims(m.id) where option=p_winning_option;
  ts:=clock_timestamp();
  for claim in select * from public.prediction_claims(m.id) where option=p_winning_option order by user_id loop
    payout:=case when m.accounting_version=2 then claim.shares else floor(pool::numeric*claim.shares/winning) end;
    if payout>0 then
      update public.profiles set points_balance=points_balance+payout where id=claim.user_id;
      insert into public.transactions(user_id,amount,reason,market_id,created_at)
        values(claim.user_id,payout,'Won market: '||m.question,m.id,ts);
    end if;
  end loop;
  update public.markets set resolved_option=p_winning_option,resolved_at=ts where id=m.id;
end $$;

-- Retain history. New markets void at equal outcome prices; legacy pools keep net refunds.
create or replace function public.delete_market(p_market_id uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare u uuid:=auth.uid(); m public.markets%rowtype; claim record; payout integer; ts timestamptz;
begin
  if u is null then raise exception 'Sign in to cancel'; end if;
  select * into m from public.markets where id=p_market_id for update;
  if not found then raise exception 'Market not found'; end if;
  if m.creator_id<>u then raise exception 'Only the creator can cancel this market'; end if;
  if m.resolved_option is not null or m.cancelled_at is not null then raise exception 'Market already settled'; end if;
  ts:=clock_timestamp();
  for claim in
    select b.user_id,sum(b.amount) spent,
      coalesce((select sum(proceeds) from public.sells where market_id=m.id and user_id=b.user_id),0) received,
      coalesce((select sum(shares) from public.prediction_claims(m.id) where user_id=b.user_id),0) held
    from public.bets b where b.market_id=m.id group by b.user_id order by b.user_id
  loop
    payout:=case when m.accounting_version=2 then floor(claim.held::numeric/cardinality(m.options))
      else greatest(0,claim.spent-claim.received) end;
    if payout>0 then
      update public.profiles set points_balance=points_balance+payout where id=claim.user_id;
      insert into public.transactions(user_id,amount,reason,market_id,created_at)
        values(claim.user_id,payout,'Refund: market cancelled - '||m.question,m.id,ts);
    end if;
  end loop;
  update public.markets set cancelled_at=ts where id=m.id;
end $$;

create or replace function public.get_portfolio_ledger()
returns table(id uuid,user_id uuid,amount integer,created_at timestamptz,market_id uuid,kind text)
language sql stable security definer set search_path=public,pg_temp as $$
  select t.id,t.user_id,t.amount,t.created_at,t.market_id,
    case when t.reason like 'Dividend from %' then 'dividend'
      when t.reason like 'Bought % shares of $%' or t.reason like 'Sold % shares of $%' then 'stock'
      when t.reason like 'Bet on:%' or t.reason like 'Bought prediction:%' or t.reason like 'Sold position:%' then 'prediction'
      when t.reason like 'Won market:%' then 'payout'
      when t.reason like 'Refund:%' then 'refund' else 'other' end
  from public.transactions t where auth.uid() is not null
$$;
revoke all on function public.buy_prediction(uuid,text,integer) from public,anon;
revoke all on function public.get_portfolio_ledger() from public,anon;
grant execute on function public.buy_prediction(uuid,text,integer),public.get_portfolio_ledger() to authenticated;
revoke all on function public.prediction_claims(uuid) from public,anon;
grant execute on function public.prediction_claims(uuid) to authenticated;

-- Refresh all portfolios when outcome prices or settlement status change.
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(
    select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='markets'
  ) then alter publication supabase_realtime add table public.markets; end if;
end $$;
commit;
