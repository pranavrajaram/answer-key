-- Local legacy fixture created before the migration.
insert into auth.users values ('00000000-0000-0000-0000-000000000031'),('00000000-0000-0000-0000-000000000032');
insert into profiles(id,username,points_balance) values
 ('00000000-0000-0000-0000-000000000031','legacy buyer',917),
 ('00000000-0000-0000-0000-000000000032','legacy other',900);
insert into markets(id,creator_id,question,options,q_values,b,closes_at) values
 ('00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000031','Legacy pool',array['Yes','No'],array[110.0,150.0],100,now()+interval '1 day');
insert into bets(market_id,user_id,option,amount) values
 ('00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000031','Yes',100),
 ('00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000032','No',100);
insert into sells(market_id,user_id,option,shares,proceeds) values
 ('00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000031','Yes',40,17);
