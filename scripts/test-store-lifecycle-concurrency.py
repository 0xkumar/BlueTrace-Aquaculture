#!/usr/bin/env python3
"""Races against the disposable local database built by test-store-lifecycle.sh."""
import os
from pathlib import Path
import subprocess
import time

CONTAINER = os.environ.get('STORE_TEST_CONTAINER', 'bluetrace-store-lifecycle-test')
DATABASE = 'store_lifecycle'
OWNER = 'e1e10000-0000-0000-0000-000000000001'
FARM = 'e1e20000-0000-0000-0000-000000000001'
POND = 'e1e30000-0000-0000-0000-000000000001'
RECEIPT = 'e1e50000-0000-0000-0000-00000000000'
CMD = ['docker', 'exec', '-i', CONTAINER, 'psql', '-X', '-qAt', '-U', 'postgres', '-d', DATABASE, '-v', 'ON_ERROR_STOP=1']

def run(sql):
    result = subprocess.run(CMD, input=sql, text=True, capture_output=True, timeout=20)
    if result.returncode:
        raise AssertionError(result.stderr)
    return result.stdout.strip()

def transaction(sql, hold=False):
    return (f"begin; set local application_name='lifecycle-race'; set local lock_timeout='5s'; "
            f"set local statement_timeout='10s'; select set_config('request.jwt.claim.sub','{OWNER}',true); "
            'set local role authenticated; ' + sql + ('; select pg_sleep(1)' if hold else '') + '; commit;')

def start(sql, hold=False):
    process = subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    process.stdin.write(transaction(sql, hold)); process.stdin.close(); process.stdin = None
    return process

def wait_holding(process):
    deadline = time.monotonic() + 4
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise AssertionError(process.communicate())
        if run("select exists(select 1 from pg_stat_activity where application_name='lifecycle-race' and wait_event='PgSleep')") == 't':
            return
        time.sleep(.03)
    raise AssertionError('First transaction never reached its hold point')

def finish(process, succeeds, error=None):
    output, failure = process.communicate(timeout=15)
    assert 'deadlock detected' not in failure.lower(), failure
    assert 'lock timeout' not in failure.lower(), failure
    assert (process.returncode == 0) == succeeds, (output, failure)
    if error:
        assert error.lower() in failure.lower(), failure
    return output

def race(first, second, succeeds, error=None):
    a = start(first, hold=True); wait_holding(a)
    b = start(second)
    finish(a, True); finish(b, succeeds, error)

def feed(product, qty=4, day='current_date-1'):
    return f"select public.save_inventory_feed_record('{POND}',{day},null,array[0,0,0,0]::numeric[],{qty},'08:00','',({product}))"

def product(receipt):
    return f"select product_id from public.inventory_receipts where id='{receipt}'"

# This setup uses fixed IDs and commits only to the disposable database.
run(Path('supabase/tests/store_purchase_deletion_concurrency_setup.sql').read_text())
exact = f"select public.add_store_purchase('{{request}}','{FARM}','Probiotics','XYZ',null,null,10,'kg',1,'bottles',1000,null,current_date)"
race(exact.format(request='e1e50000-0000-0000-0000-000000000011'),
     exact.format(request='e1e50000-0000-0000-0000-000000000012'), True)
assert run(f"select count(distinct product_id)||':'||count(*) from public.inventory_receipts where id in ('e1e50000-0000-0000-0000-000000000011','e1e50000-0000-0000-0000-000000000012')") == '1:2'
print('PASS Concurrent purchases reuse the exact variant.')

r1, r2 = RECEIPT+'1', RECEIPT+'2'
race(f"select public.set_store_purchase_blocked(gen_random_uuid(),'{FARM}','{r1}',true,0)",
     feed(product(r1)), False, 'not enough available stock')
assert run(f"select remaining from public.inventory_receipts where id='{r1}'") == '10.000'
print('PASS Blocking stock wins safely against waiting consumption.')

race(feed(product(r2)),
     f"select public.delete_store_purchase(gen_random_uuid(),'{FARM}','{r2}','purchase',0)",
     False, 'supplied stock')
assert run(f"select remaining from public.inventory_receipts where id='{r2}'") == '6.000'
print('PASS Consumption prevents a waiting purchase deletion.')

r3='e1e50000-0000-0000-0000-000000000013'
run(transaction(f"select public.add_inventory_purchase('{r3}','{FARM}','Feed','CP','CP',4,10,'kg',25,'bags',1000)"))
p3=run(product(r3))
race(f"select public.delete_store_purchase(gen_random_uuid(),'{FARM}','{r3}','purchase',0)",
     feed(f"select '{p3}'::uuid", day='current_date-2'), False, 'not enough available stock')
assert run(f"select count(*) from public.inventory_allocations where receipt_id='{r3}'") == '0'
print('PASS Deletion leaves no allocation for waiting consumption.')

reset=f"select public.reset_farm_data('e1e60000-0000-0000-0000-000000000001','{FARM}','Deletion Store')"
a=start(reset,hold=True);wait_holding(a)
stale_purchase=start(exact.format(request='e1e50000-0000-0000-0000-000000000014'))
stale_feed=start(feed(product(r2), qty=5))
stale_pond=start(f"update public.ponds set notes='Stale update' where id='{POND}'")
retry=start(reset)
first_output=finish(a,True)
finish(stale_purchase,False,'reset')
finish(stale_feed,False)
finish(stale_pond,True)
retry_output=finish(retry,True)
assert first_output.strip().splitlines()[-1] == retry_output.strip().splitlines()[-1]
assert run(f"select count(*) from public.inventory_receipts where id='{r2}'") == '0'
assert run(f"select count(*) from public.farm_reset_requests where previous_farm_id='{FARM}'") == '1'
assert run(f"select count(*) from public.ponds where farm_id='{FARM}'") == '0'
assert run(f"select count(*) from public.farms where id='{FARM}'") == '0'
print('PASS Complete reset rejects stale purchases and feed; stale pond edits affect zero rows; retry creates no duplicate farm.')
