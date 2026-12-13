"""Race two different definitions of the same name through independent clients."""
import concurrent.futures
import subprocess
import sys

container = sys.argv[1]

def run(sql):
    return subprocess.run(['docker', 'exec', '-i', container, 'psql', '-U',
        'postgres', '-d', 'purchase_deletion', '-v', 'ON_ERROR_STOP=1'],
        input=sql, text=True, capture_output=True, timeout=30)

prefix = """begin;
select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000001',true);
set local role authenticated;
"""
for index in range(3):
    name = f'Concurrent product {index}'
    statements = [prefix + f"""
select public.add_store_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
 'Probiotics','{name}',null,null,2,'kg',0.5,'packets',100,null,current_date);
select pg_sleep(0.3);
commit;
""", prefix + f"""
select public.add_inventory_purchase(gen_random_uuid(),'ca200000-0000-0000-0000-000000000001',
 'Minerals','{name.upper()}',null,null,2,'kg',1,'bottles',100);
select pg_sleep(0.3);
commit;
"""]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(run, statements))
    assert sum(r.returncode == 0 for r in results) == 1, [(r.returncode, r.stderr) for r in results]
    failure = next(r for r in results if r.returncode)
    assert 'This product already exists' in failure.stderr, failure.stderr
    check = run(f"select count(*) from public.inventory_products where farm_id='ca200000-0000-0000-0000-000000000001' and public.store_product_name_key(name)='{name.lower()}';")
    assert check.returncode == 0 and '\n     1\n' in check.stdout, check.stdout + check.stderr
print('PASS Three concurrent old/new API races: exactly one product definition and one purchase accepted each time.')
