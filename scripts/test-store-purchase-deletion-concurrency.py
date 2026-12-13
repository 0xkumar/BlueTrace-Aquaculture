"""Race purchase deletion against pond consumption in an isolated test DB."""

import subprocess
import sys

container = sys.argv[1]
command = ['docker', 'exec', '-i', container, 'psql', '-U', 'postgres',
           '-d', 'purchase_deletion', '-v', 'ON_ERROR_STOP=1', '-q', '-t', '-A']
farm = 'e1e20000-0000-0000-0000-000000000001'
pond = 'e1e30000-0000-0000-0000-000000000001'
actor = 'e1e10000-0000-0000-0000-000000000001'
auth = f"select set_config('request.jwt.claim.sub','{actor}',true); set local role authenticated;"

for index, consumption_first in [(1, True), (2, False)]:
    receipt = f'e1e50000-0000-0000-0000-00000000000{index}'
    delete = f"select public.delete_store_purchase(gen_random_uuid(),'{farm}','{receipt}','purchase',0);"
    consume = (
        f"select public.save_pond_record_entries('{pond}',true,jsonb_build_array("
        f"jsonb_build_object('id',gen_random_uuid(),'date',current_date-{index},"
        "'name','Feed','session',1,'quantity',1,'inventory_product_id',"
        f"(select product_id from public.inventory_receipts where id='{receipt}'))));"
    )
    first_sql, second_sql = (consume, delete) if consumption_first else (delete, consume)
    first = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True)
    first.stdin.write(
        f"begin; select id from public.farms where id='{farm}' for update;"
        f"select 'LOCKED'; {auth} {first_sql} select pg_sleep(0.5); commit;"
    )
    first.stdin.close()
    first.stdin = None
    opening = []
    for line in first.stdout:
        opening.append(line)
        if line.strip() == 'LOCKED':
            break
    else:
        raise RuntimeError('First transaction did not acquire the farm lock: ' + ''.join(opening))
    second = subprocess.run(command, input=f'begin; {auth} {second_sql} commit;',
                            text=True, capture_output=True, timeout=30)
    rest, _ = first.communicate(timeout=30)
    assert first.returncode == 0, ''.join(opening) + rest
    assert second.returncode != 0, 'Both deletion and consumption succeeded'
    assert any(word in second.stderr.lower() for word in ['stock', 'product']), second.stderr
    check = (
        f"exists(select 1 from public.inventory_receipts where id='{receipt}' and remaining=9 and ever_used)"
        if consumption_first else
        f"not exists(select 1 from public.inventory_receipts where id='{receipt}')"
    )
    result = subprocess.run(command, input=f'select {check};', text=True,
                            capture_output=True, check=True, timeout=30)
    assert result.stdout.strip() == 't', result.stdout
    print(f"PASS Concurrent purchase deletion: {'pond use' if consumption_first else 'deletion'} wins; the competing action is rejected.")
