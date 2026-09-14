begin;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000031',true);
set local role authenticated;
do $$
declare
 m uuid; cost integer; received integer; balance integer; q float8[];
 legacy uuid:='00000000-0000-0000-0000-000000000101';
begin
 assert (select points_balance=917 from profiles where id=auth.uid()), 'Migration changed cash';
 assert (select shares=100 from bets where market_id=legacy and user_id=auth.uid()), 'Migration changed legacy stake';
 assert (select shares=60 from prediction_claims(legacy) where user_id=auth.uid()), 'Legacy sale not subtracted';
 begin
   perform buy_prediction(legacy,'Yes',10);
   raise exception 'Legacy trade was accepted';
 exception when raise_exception then
   if sqlerrm not like 'This legacy pool%' then raise; end if;
 end;
 perform resolve_market(legacy,'Yes');
 assert (select points_balance=1100 from profiles where id=auth.uid()), 'Legacy pool should pay remaining 183 points';

 insert into markets(creator_id,question,options,q_values,b,closes_at)
   values(auth.uid(),'New share market',array['Yes','No'],array[50.0,50.0],100,now()+interval '1 day') returning id into m;
 assert (select accounting_version=2 from markets where id=m);
 cost:=buy_prediction(m,'Yes',10);
 assert cost=6, format('10 shares should cost 6, got %s',cost);
 assert (select amount=6 and shares=10 from bets where market_id=m);
 assert (select q_values=array[60.0,50.0]::float8[] from markets where id=m), 'Server must calculate supply';
 received:=sell_position(m,'Yes',4);
 assert received=2;
 assert (select shares=6 from prediction_claims(m) where user_id=auth.uid());
 q:=(select q_values from markets where id=m);
 begin
   perform place_bet(m,'Yes',1,array[1000000.0,0.0]);
   raise exception 'Old client overwrote supply';
 exception when raise_exception then
   if sqlerrm not like 'Trading has changed%' then raise; end if;
 end;
 assert (select q_values=q from markets where id=m);
 begin
   perform sell_position(m,'Yes',7);
   raise exception 'Oversell accepted';
 exception when raise_exception then
   if sqlerrm not like 'You only hold%' then raise; end if;
 end;
 begin
   perform buy_prediction(m,'Yes',null);
   raise exception 'Null quantity accepted';
 exception when raise_exception then
   if sqlerrm not like 'Choose 1 to%' then raise; end if;
 end;
 begin
   perform buy_prediction(m,'Yes',100000);
   raise exception 'Unaffordable buy accepted';
 exception when raise_exception then
   if sqlerrm <> 'Insufficient points' then raise; end if;
 end;
 balance:=(select points_balance from profiles where id=auth.uid());
 perform resolve_market(m,'Yes');
 assert (select points_balance=balance+6 from profiles where id=auth.uid()), 'Sold shares paid again';
 begin
   perform resolve_market(m,'Yes');
   raise exception 'Double settlement accepted';
 exception when raise_exception then
   if sqlerrm <> 'Market already settled' then raise; end if;
 end;
 assert (select resolved_at is not null from markets where id=m);

 insert into markets(creator_id,question,options,q_values,b,closes_at)
   values(auth.uid(),'Cancelled market',array['Yes','No'],array[50.0,50.0],100,now()+interval '1 day') returning id into m;
 perform buy_prediction(m,'Yes',10);
 perform sell_position(m,'Yes',4);
 balance:=(select points_balance from profiles where id=auth.uid());
 perform delete_market(m);
 assert (select points_balance=balance+3 from profiles where id=auth.uid()), 'Void pays half a point per remaining share';
 assert (select cancelled_at is not null from markets where id=m), 'Cancellation must retain the market';
 assert (select count(*)=1 from bets where market_id=m), 'Cancellation deleted history';
 begin
   perform delete_market(m);
   raise exception 'Double cancellation accepted';
 exception when raise_exception then
   if sqlerrm <> 'Market already settled' then raise; end if;
 end;
 assert not has_function_privilege('anon','public.buy_prediction(uuid,text,integer)','execute');
 assert not has_function_privilege('anon','public.get_portfolio_ledger()','execute');
 assert exists(select 1 from get_portfolio_ledger() where kind='prediction');
 assert exists(select 1 from get_portfolio_ledger() where kind='payout');
 assert abs(lmsr_cost(array[100000.0,100000.0],100)-(100000+100*ln(2)))<0.000001;
end $$;
rollback;
