"""Run actual RPCs in a disposable local PostgreSQL cluster. Never reads .env files."""
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import tempfile
import sys

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='ak-stocks-') as directory:
    folder = Path(directory)
    env = {**os.environ, 'PGHOST': directory, 'PGPORT': '5432', 'PGDATABASE': 'postgres'}
    def run(*args, **kwargs):
        return subprocess.run(args, cwd=root, env=env, text=True, check=True, **kwargs)
    run('initdb', '-D', str(folder / 'db'), '-A', 'trust', '-E', 'UTF8', stdout=subprocess.DEVNULL)
    run('pg_ctl', '-D', str(folder / 'db'), '-l', str(folder / 'log'), '-o',
        f"-k {directory} -c listen_addresses=''", 'start', stdout=subprocess.DEVNULL)
    try:
        setup = '''create role anon; create role authenticated;
create schema auth; create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema public, auth to authenticated, anon;
alter default privileges in schema public grant all on tables to authenticated, anon;
'''
        for name in ['schema.sql', 'addons.sql', 'stocks.sql']:
            # Verify both existing installations plus migration and fresh installs.
            if '--fresh' in sys.argv:
                setup += (root / 'supabase' / name).read_text()
            else:
                setup += run('git', 'show', f'HEAD:supabase/{name}', capture_output=True).stdout
        if '--baseline' not in sys.argv:
            setup += (root / 'supabase/stock-audit-fixes.sql').read_text()
        run('psql', '-X', '-v', 'ON_ERROR_STOP=1', '-q', input=setup, stdout=subprocess.DEVNULL)
        run('psql', '-X', '-v', 'ON_ERROR_STOP=1', '-q', '-f', 'tests/stocks.sql')
        # Two requests race for the same cash, then the same shares.
        run('psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', input="""
insert into auth.users values ('00000000-0000-0000-0000-000000000021'), ('00000000-0000-0000-0000-000000000022');
insert into profiles(id,username,points_balance) select id, right(id::text,2),150 from auth.users;
""", stdout=subprocess.DEVNULL)
        def trade(sql):
            return subprocess.run(['psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1'],
                cwd=root, env=env, text=True, capture_output=True, input="""
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000021',false);
""" + sql)
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(trade, [
                "select buy_stock((select id from stocks where ticker='21'),10);",
                "select buy_stock((select id from stocks where ticker='22'),10);",
            ]))
        assert sum(r.returncode == 0 for r in results) == 1, 'Concurrent buys overspent cash'
        assert any('Insufficient points' in r.stderr for r in results)
        sale = "select sell_stock((select stock_id from stock_holdings where shares=10),10);"
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(trade, [sale, sale]))
        assert sum(r.returncode == 0 for r in results) == 1, 'Concurrent sells spent the same shares twice'
        run('psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', input="""
do $$ begin
 assert not exists(select 1 from stocks where shares_outstanding<>0);
 assert not exists(select 1 from stock_holdings where shares<>0);
 assert (select points_balance=148 from profiles where username='21');
end $$;
""", stdout=subprocess.DEVNULL)
        print('Stock SQL and concurrent-trade checks passed in disposable PostgreSQL.')
        if '--baseline' not in sys.argv:
            run('psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-f', 'tests/predictions-before.sql')
            run('psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-f', 'supabase/prediction-accounting.sql')
            run('psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-f', 'tests/predictions.sql')
            run('psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', input="""
insert into markets(creator_id,question,options,q_values,b,closes_at) values
 ('00000000-0000-0000-0000-000000000021','Race A',array['Yes','No'],array[50.0,50.0],100,now()+interval '1 day'),
 ('00000000-0000-0000-0000-000000000021','Race B',array['Yes','No'],array[50.0,50.0],100,now()+interval '1 day');
""", stdout=subprocess.DEVNULL)
            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(trade, [
                    "select buy_prediction((select id from markets where question='Race A'),'Yes',200);",
                    "select buy_prediction((select id from markets where question='Race B'),'Yes',200);",
                ]))
            assert sum(r.returncode == 0 for r in results) == 1, 'Concurrent prediction buys overspent cash'
            sale = "select sell_position((select market_id from bets where user_id=auth.uid()),'Yes',200);"
            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(pool.map(trade, [sale, sale]))
            assert sum(r.returncode == 0 for r in results) == 1, 'Concurrent prediction sales spent the same shares twice'
            run('psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', input="""
do $$ begin
 assert (select points_balance=147 from profiles where username='21');
end $$;
""", stdout=subprocess.DEVNULL)
            print('Prediction migration, settlement and concurrency checks passed in disposable PostgreSQL.')
    finally:
        run('pg_ctl', '-D', str(folder / 'db'), '-m', 'immediate', 'stop', stdout=subprocess.DEVNULL)
