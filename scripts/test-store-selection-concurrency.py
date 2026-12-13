"""Exercise the new Store writers against the dedicated local test database."""
import json
import subprocess
import threading
from concurrent.futures import ThreadPoolExecutor

CONTAINER = 'bluetrace-store-selection-test'
DATABASE = 'store_selection'
OWNER = 'e2d10000-0000-0000-0000-000000000001'
FARM = 'e2d20000-0000-0000-0000-000000000001'


def sql(text, authenticated=False):
    if authenticated:
        text = f"set request.jwt.claim.sub='{OWNER}'; set role authenticated; " + text
    return subprocess.run(['docker', 'exec', CONTAINER, 'psql', '-U', 'postgres', '-d', DATABASE,
        '-Atq', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose', '-c', text],
        text=True, capture_output=True)


def checked(text, authenticated=False):
    result = sql(text, authenticated)
    assert result.returncode == 0, result.stderr
    return result.stdout.strip()


def race(statements):
    barrier = threading.Barrier(len(statements))
    def run(statement):
        barrier.wait(timeout=10)
        return sql(statement, True)
    with ThreadPoolExecutor(max_workers=len(statements)) as executor:
        return list(executor.map(run, statements))


checked(f"insert into auth.users(id,phone,raw_user_meta_data) values('{OWNER}','+919700009997','{{}}'); "
        f"insert into public.farms(id,name,owner_user_id) values('{FARM}','Concurrency test','{OWNER}');")
receipts = ['e2d50000-0000-0000-0000-000000000001', 'e2d50000-0000-0000-0000-000000000002']
statements = [f"select public.add_store_purchase_with_notice('{receipt}','{FARM}','{category}',"
    "'Concurrent XYZ',null,null,10,'kg',1,'bags',100,null,current_date)"
    for receipt, category in zip(receipts, ['Minerals', 'Probiotics'])]
results = race(statements)
assert all(result.returncode == 0 for result in results), [r.stderr for r in results]
notices = [json.loads(r.stdout.strip())['conflicting_categories'] for r in results]
assert any(notice for notice in notices), 'Concurrent duplicate did not produce a warning'
assert checked(f"select count(*) from public.inventory_receipts where id in ('{receipts[0]}','{receipts[1]}')") == '2'
checked(statements[0], True)
assert checked(f"select count(*) from public.inventory_receipts where id in ('{receipts[0]}','{receipts[1]}')") == '2'
print('PASS Concurrent cross-category additions warn without blocking; request replay creates no extra purchase.')

statements = [f"select public.edit_inventory_purchase('{request}','{FARM}','{receipts[0]}',10,'kg',null,current_date,0,"
    f"'{{\"category\":\"{category}\",\"category_only\":true}}')"
    for request, category in [('e2d70000-0000-0000-0000-000000000001', 'Chemicals'),
                              ('e2d70000-0000-0000-0000-000000000002', 'Other')]]
results = race(statements)
assert sum(r.returncode == 0 for r in results) == 1, [r.stderr for r in results]
assert any('40001' in r.stderr for r in results), 'Stale concurrent edit was not rejected'
assert checked(f"select revision from public.inventory_receipts where id='{receipts[0]}'") == '1'
print('PASS Concurrent category edits accept one revision and reject the stale writer.')

receipt = 'e2d50000-0000-0000-0000-000000000003'
checked(f"select public.add_store_purchase('{receipt}','{FARM}','Other','Deletion race',null,null,1,'kg',1,'bags',10,null,current_date)", True)
results = race([
    f"select public.delete_store_purchase('e2d80000-0000-0000-0000-000000000001','{FARM}','{receipt}','purchase',0)",
    f"select public.add_store_purchase('e2d50000-0000-0000-0000-000000000004','{FARM}','Other','Deletion race',null,null,1,'kg',1,'bags',10,null,current_date)",
])
assert all(r.returncode == 0 for r in results), [r.stderr for r in results]
assert checked(f"select count(*) from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id "
    f"where p.farm_id='{FARM}' and p.name='Deletion race' and r.remaining=1") == '1'
print('PASS Concurrent deletion and restocking preserve the surviving purchase and its stock.')
