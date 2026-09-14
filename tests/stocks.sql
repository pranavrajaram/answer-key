begin;
insert into auth.users values ('00000000-0000-0000-0000-000000000011'), ('00000000-0000-0000-0000-000000000012');
insert into public.profiles(id, username) values
 ('00000000-0000-0000-0000-000000000011','buyer'),
 ('00000000-0000-0000-0000-000000000012','friend');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
do $$
declare
 s uuid; e uuid; n integer; before_balance integer;
begin
 select id into s from stocks where profile_id = '00000000-0000-0000-0000-000000000012';
 -- Whole-point buy/sell rounding must match the browser and prevent round-trip gains.
 update stocks set base_price=10.25 where id=s;
 n := buy_stock(s,1);
 assert n=11, format('Preview says 11, SQL charges %s', n);
 n := sell_stock(s,1);
 assert n=10, format('Preview says 10, SQL pays %s', n);
 update stocks set base_price=10.3 where id=s;
 before_balance := (select points_balance from profiles where id=auth.uid());
 perform buy_stock(s,3);
 perform sell_stock(s,1);
 perform sell_stock(s,1);
 perform sell_stock(s,1);
 assert (select points_balance<=before_balance from profiles where id=auth.uid()), 'Split-sale rounding minted points';
 -- Start the settlement scenario with a clean ledger.
 delete from transactions; delete from stock_trades;
 update profiles set points_balance=1000 where id=auth.uid();
 update stocks set base_price=10 where id=s;
 n := buy_stock(s,10);
 assert n=126, '10-share buy should cost 125 + 1 fee';
 assert (select points_balance=874 from profiles where id=auth.uid());
 e := propose_event(s,'custom','Price increase',2,0);
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
 assert confirm_event(e,1)='applied';
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
 assert (select base_price+slope*shares_outstanding=25 from stocks where id=s);
 assert (select points_balance=874 from profiles where id=auth.uid()), 'Price gains must not mint spendable cash';
 assert (select shares=10 from stock_holdings where stock_id=s and user_id=auth.uid());
 -- Reconfirming an applied event cannot apply the multiplier twice.
 perform confirm_event(e,1);
 assert (select base_price=20 from stocks where id=s);
 n := sell_stock(s,4);
 assert n=95, format('Partial sale should net 95, got %s',n);
 assert (select points_balance=969 from profiles where id=auth.uid());
 assert (select shares=6 from stock_holdings where stock_id=s and user_id=auth.uid());
 n := sell_stock(s,6);
 assert n=128, format('Full sale should net 128, got %s',n);
 assert (select points_balance=1097 from profiles where id=auth.uid());
 assert (select shares_outstanding=0 from stocks where id=s);
 assert (select points_balance=1000+(select sum(amount) from transactions where user_id=auth.uid()) from profiles where id=auth.uid());
 before_balance := (select points_balance from profiles where id=auth.uid());
 begin
   perform sell_stock(s,1);
   raise exception 'Oversell was accepted';
 exception when raise_exception then
   if sqlerrm not like 'You only hold%' then raise; end if;
 end;
 assert (select points_balance=before_balance from profiles where id=auth.uid());
 begin
   perform buy_stock(s,10000);
   raise exception 'Unaffordable buy was accepted';
 exception when raise_exception then
   if sqlerrm <> 'Insufficient points' then raise; end if;
 end;
 -- Dividends use treasury cash, credit the ledger, and cannot pay twice.
 perform buy_stock(s,2);
 update stocks set treasury=3 where id=s;
 e := propose_event(s,'custom','Dividend',1,5);
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
 perform confirm_event(e,1);
 assert (select treasury=0 from stocks where id=s);
 assert (select sum(amount)=3 from transactions where reason like 'Dividend%');
 perform confirm_event(e,1);
 assert (select sum(amount)=3 from transactions where reason like 'Dividend%');
 -- An administrator disputing an event must not apply it.
 update profiles set is_admin=true where id=auth.uid();
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
 e := propose_event(s,'custom','Disputed event',2,0);
 perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000012',true);
 assert confirm_event(e,-1)='pending', 'Admin dispute applied the event';
 assert not has_function_privilege('anon','public._apply_stock_event(uuid)','execute');
 assert not has_function_privilege('authenticated','public._apply_stock_event(uuid)','execute');
 assert not has_column_privilege('authenticated','public.profiles','points_balance','UPDATE');
 assert not has_column_privilege('authenticated','public.profiles','is_admin','INSERT');
 assert not has_table_privilege('authenticated','public.transactions','INSERT');
 assert not has_table_privilege('authenticated','public.bets','INSERT');
 assert not has_function_privilege('anon','public.resolve_market(uuid,text)','execute');
end $$;
-- Preserve the existing signup request while rejecting invented opening balances.
insert into auth.users values ('00000000-0000-0000-0000-000000000013');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000013',true);
set local role authenticated;
insert into profiles(id,username,points_balance) values (auth.uid(),'newcomer',1000);
do $$
begin
 assert not exists(select 1 from transactions where user_id<>auth.uid()), 'Private ledger visibility changed';
 assert (select count(*)>0 from get_stats_transactions()), 'Stats ledger is inaccessible';
 assert exists(select 1 from stocks where profile_id=auth.uid()), 'Signup stock was not created';
 perform buy_stock((select id from stocks where profile_id=auth.uid()),1);
 perform sell_stock((select id from stocks where profile_id=auth.uid()),1);
end $$;
rollback;
