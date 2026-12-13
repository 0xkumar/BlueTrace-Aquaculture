\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$begin if value is distinct from true then raise exception 'FAILED: %',label;end if;end$$;
create function pg_temp.denied(statement text) returns void language plpgsql security invoker as $$begin begin execute statement;exception when others then return;end;raise exception 'Unexpectedly allowed: %',statement;end$$;
select pg_temp.assert_true((select first_replied_at is not null from public.community_questions where id='e0000000-0000-0000-0000-000000000002'),'Legacy question locks backfilled, including removed responses');
select pg_temp.assert_true((select first_replied_at is not null from public.community_answers where id='e0000000-0000-0000-0000-000000000003'),'Legacy direct reply locks backfilled');
insert into auth.users(id,phone,raw_user_meta_data) values
 ('e1000000-0000-0000-0000-000000000001','+918811111111','{"full_name":"Alice"}'),
 ('e1000000-0000-0000-0000-000000000002','+918822222222','{"full_name":"Bob"}'),
 ('e1000000-0000-0000-0000-000000000003','+918833333333','{"full_name":"Admin"}');
update public.profiles set user_type='ADMIN' where id='e1000000-0000-0000-0000-000000000003';
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into storage.objects(bucket_id,name) values('community-photos','e1000000-0000-0000-0000-000000000001/e2000000-0000-0000-0000-000000000001.jpg');
select public.community_create_question('Morning pond question','Which water readings should I record?','Water quality',gen_random_uuid(),array['e1000000-0000-0000-0000-000000000001/e2000000-0000-0000-0000-000000000001.jpg']) as q \gset
select set_config('test.owner_q',:'q',true);
select public.community_edit_post(:'q',null,'Which morning observations should I record?',1,'Morning observations','Water quality');
select public.community_edit_post(:'q',null,'Which morning observations should I record?',1,'Morning observations','Water quality');
select pg_temp.assert_true((select revision=2 and updated_at is not null and title='Morning observations' from public.community_questions where id=:'q'),'Question edit and identical retry');
select pg_temp.assert_true((select count(*)=1 from public.community_photos where question_id=:'q'),'Edit retains photo');
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,null,'A stale overwrite of the question',1,'Stale question','General')$$);
select pg_temp.denied($$select public.community_report(current_setting('test.owner_q')::uuid,null,'Spam')$$);
select public.community_create_question('Delete my question','Nobody has answered this question','General',gen_random_uuid()) as deleted \gset
select public.community_delete_own_post(:'deleted',null,1);
select public.community_delete_own_post(:'deleted',null,1);
select pg_temp.assert_true(not exists(select 1 from public.community_feed(p_id=>:'deleted')),'Deleted question hidden with idempotent retry');
reset role;
select pg_temp.assert_true((select removed_at is not null and removed_by='e1000000-0000-0000-0000-000000000001' and revision=2 from public.community_questions where id=:'deleted'),'Deletion retains author history');
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,null,'Another user cannot change this question',2,'Not mine','General')$$);
select pg_temp.denied($$select public.community_delete_own_post(current_setting('test.owner_q')::uuid,null,2)$$);
select pg_temp.denied($$update public.community_questions set body='Direct write bypass attempt' where id=current_setting('test.owner_q')::uuid$$);
select public.community_add_answer(:'q','Record the time of your readings.',gen_random_uuid()) as answer \gset
select set_config('test.owner_a',:'answer',true);
select public.community_edit_post(:'q',:'answer','Record both the time and temperature.',1);
select public.community_edit_post(:'q',:'answer','Record both the time and temperature.',1);
select public.community_add_answer(:'q','Another independent answer.',gen_random_uuid()) as independent \gset
select public.community_edit_post(:'q',:'answer','Independent answers do not lock this reply.',2);
select pg_temp.assert_true((select revision=3 and first_replied_at is null from public.community_answers where id=:'answer'),'Unrelated new answers do not lock an existing answer');
select pg_temp.denied($$select public.community_report(current_setting('test.owner_q')::uuid,current_setting('test.owner_a')::uuid,'Spam')$$);
select public.community_create_question('Another discussion','A separate discussion for cross-thread tests','General',gen_random_uuid()) as other \gset
select pg_temp.denied(format('select public.community_add_answer(%L,%L,gen_random_uuid(),%L)',:'other','Wrong thread',:'answer'));
select pg_temp.denied(format('select public.community_edit_post(%L,%L,%L,3)',:'other',:'answer','Wrong thread'));
reset role;
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,null,'This question has already been answered',2,'Cannot change now','General')$$);
select pg_temp.denied($$select public.community_delete_own_post(current_setting('test.owner_q')::uuid,null,2)$$);
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,current_setting('test.owner_a')::uuid,'Someone else answer',3)$$);
select public.community_add_answer(:'q','Thanks, what time should I measure?',gen_random_uuid(),:'answer') as child \gset
select set_config('test.owner_child',:'child',true);
select public.community_edit_post(:'q',:'child','Thanks, should I measure before feeding?',1);
select public.community_report(:'q',:'answer','Misleading information');
reset role;
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,current_setting('test.owner_a')::uuid,'Locked answer edit',3)$$);
select pg_temp.denied($$select public.community_delete_own_post(current_setting('test.owner_q')::uuid,current_setting('test.owner_a')::uuid,3)$$);
select public.community_add_answer(:'q','Measure before feeding.',gen_random_uuid(),:'child') as grandchild \gset
select public.community_edit_post(:'q',:'grandchild','Measure before the first feed.',1);
select public.community_delete_own_post(:'q',:'grandchild',2);
select public.community_delete_own_post(:'q',:'grandchild',2);
reset role;
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,current_setting('test.owner_child')::uuid,'Must remain locked',2)$$);
select pg_temp.denied($$select public.community_delete_own_post(current_setting('test.owner_q')::uuid,current_setting('test.owner_child')::uuid,2)$$);
select pg_temp.assert_true((select count(*)=1 from public.community_reports),'Other-author reports still work');
reset role;
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select public.community_block_user('e1000000-0000-0000-0000-000000000001',true,'Temporary posting restriction');
reset role;
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,null,'Blocked account edit attempt',2,'Blocked edit','General')$$);
select public.community_report(:'other',null,'Spam');
reset role;
set local role anon;
select pg_temp.denied($$select public.community_edit_post(current_setting('test.owner_q')::uuid,null,'Anonymous edit attempt',2,'Anonymous edit','General')$$);
select pg_temp.denied($$select public.community_delete_own_post(current_setting('test.owner_q')::uuid,null,2)$$);
reset role;
select pg_temp.assert_true((select count(*)>=6 from public.audit_logs where action like 'COMMUNITY_AUTHOR_%'),'Owner actions audited');
rollback;
\echo 'PASS Community owner permissions, locks, retries, revisions, reporting, nested replies, photos and upgrade backfill'
