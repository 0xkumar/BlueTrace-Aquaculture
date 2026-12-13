"""Exercise incoming replies against author actions in separate DB sessions."""
import subprocess
import sys
import time

container = sys.argv[1]
command = ['docker', 'exec', '-i', container, 'psql', '-U', 'postgres', '-d', 'owner_actions', '-v', 'ON_ERROR_STOP=1', '-q', '-At']
alice = 'f1000000-0000-0000-0000-000000000001'
bob = 'f1000000-0000-0000-0000-000000000002'

def sql(statement):
    return subprocess.run(command, input=statement, capture_output=True, text=True)

def transaction(user, action, pause=False, name='owner-race'):
    return f"begin; set local application_name='{name}'; select set_config('request.jwt.claim.sub','{user}',true); set local role authenticated; {action}; " + ('select pg_sleep(2); ' if pause else '') + 'commit;'

for number in range(1, 5):
    q = f'f2000000-0000-0000-0000-{number:012}'
    a = f'f3000000-0000-0000-0000-{number:012}'
    if number == 1:
        first = (bob, f"select public.community_add_answer('{q}','Incoming answer',gen_random_uuid())")
        second = (alice, f"select public.community_delete_own_post('{q}',null,1)")
        expected = 'received a reply'
    elif number == 2:
        first = (alice, f"select public.community_delete_own_post('{q}',null,1)")
        second = (bob, f"select public.community_add_answer('{q}','Incoming answer',gen_random_uuid())")
        expected = 'Question unavailable'
    elif number == 3:
        first = (bob, f"select public.community_delete_own_post('{q}','{a}',1)")
        second = (alice, f"select public.community_add_answer('{q}','Incoming direct reply',gen_random_uuid(),'{a}')")
        expected = 'visible reply'
    else:
        first = (alice, f"select public.community_add_answer('{q}','Incoming direct reply',gen_random_uuid(),'{a}')")
        second = (bob, f"select public.community_edit_post('{q}','{a}','Unsafe concurrent edit',1)")
        expected = 'direct reply'
    name = f'owner-race-{number}'
    process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    process.stdin.write(transaction(*first, pause=True, name=name))
    process.stdin.close()
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        active = sql(f"select exists(select 1 from pg_stat_activity where application_name='{name}' and wait_event='PgSleep');")
        if active.returncode == 0 and active.stdout.strip() == 't':
            break
        if process.poll() is not None:
            raise AssertionError(process.stderr.read())
        time.sleep(.05)
    else:
        process.kill()
        raise AssertionError('First operation did not reach its held-lock window')
    started = time.monotonic()
    result = sql(transaction(*second))
    blocked_for = time.monotonic() - started
    process.wait(timeout=10)
    assert process.returncode == 0, process.stderr.read()
    assert result.returncode != 0 and expected in result.stderr, result.stdout + result.stderr
    assert blocked_for > .5, 'Competing action did not wait for the row lock'
    print(f'PASS Concurrent author/reply scenario {number}: row lock waited, competing unsafe operation rejected')

checks = [
    "select removed_at is null and first_replied_at is not null from public.community_questions where id='f2000000-0000-0000-0000-000000000001'",
    "select removed_at is not null from public.community_questions where id='f2000000-0000-0000-0000-000000000002'",
    "select count(*)=0 from public.community_answers where question_id='f2000000-0000-0000-0000-000000000002'",
    "select removed_at is not null from public.community_answers where id='f3000000-0000-0000-0000-000000000003'",
    "select count(*)=1 from public.community_answers where question_id='f2000000-0000-0000-0000-000000000003'",
    "select body='Original answer' and first_replied_at is not null from public.community_answers where id='f3000000-0000-0000-0000-000000000004'",
]
for check in checks:
    result = sql(check + ';')
    assert result.returncode == 0 and result.stdout.strip() == 't', result.stdout + result.stderr
print('PASS Concurrent questions and replies retain consistent content, visibility and lock markers')
