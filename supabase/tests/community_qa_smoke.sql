\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$begin if value is distinct from true then raise exception 'FAILED: %',label;end if;end$$;
create function pg_temp.denied(statement text) returns void language plpgsql security invoker as $$begin begin execute statement;exception when others then return;end;raise exception 'Unexpectedly allowed: %',statement;end$$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('c1000000-0000-0000-0000-000000000001','+919111111111','{"full_name":"Anil Farmer"}'),
 ('c1000000-0000-0000-0000-000000000002','+919222222222','{"full_name":"Maya Farmer"}'),
 ('c1000000-0000-0000-0000-000000000003','+919333333333','{"full_name":"Expert Technician"}'),
 ('c1000000-0000-0000-0000-000000000004','+919444444444','{"full_name":"Admin"}'),
 ('c1000000-0000-0000-0000-000000000005','+919555555555','{"full_name":"Suspended"}');
update public.profiles set user_type='ADMIN' where id='c1000000-0000-0000-0000-000000000004';
update public.profiles set user_type='TECHNICIAN' where id='c1000000-0000-0000-0000-000000000003';
update public.profiles set status='SUSPENDED' where id='c1000000-0000-0000-0000-000000000005';
insert into public.farms(name,owner_user_id) values('Private farm','c1000000-0000-0000-0000-000000000001');
insert into public.feed_products(brand,product_name) values('Test','Private feed');
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.expert_questions(title,body,topic) values('Earlier private question','Keep these details private.','General');
insert into storage.objects(bucket_id,name) values('community-photos','c1000000-0000-0000-0000-000000000001/c2000000-0000-0000-0000-000000000001.jpg');
select public.community_create_question('Water quality question','How do I record morning water observations?','Water quality','c3000000-0000-0000-0000-000000000001',array['c1000000-0000-0000-0000-000000000001/c2000000-0000-0000-0000-000000000001.jpg']) as q1 \gset
select set_config('test.q1',:'q1',true);
select pg_temp.assert_true((select count(*)=1 from public.community_feed()),'Farmer sees new question');
select pg_temp.assert_true((select author_name='Anil Farmer' and author_id=auth.uid() from public.community_questions where id=:'q1'),'Server assigns author');
select pg_temp.assert_true(public.community_create_question('Water quality question','How do I record morning water observations?','Water quality','c3000000-0000-0000-0000-000000000001')=:'q1','Question retry is idempotent');
select pg_temp.denied($$select public.community_create_question('Different question','How do I record morning water observations?','Water quality','c3000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$insert into public.community_questions(author_id,author_name,author_role,title,body,topic,request_key) values(auth.uid(),'Admin','ADMIN','Forged question','Forged details here','General',gen_random_uuid())$$);
delete from storage.objects where bucket_id='community-photos';
select pg_temp.assert_true((select count(*)=1 from storage.objects where bucket_id='community-photos'),'Committed photo cannot be deleted');
update storage.objects set name='changed.jpg' where bucket_id='community-photos';
select pg_temp.assert_true((select count(*)=1 from storage.objects where name like '%000001.jpg'),'Committed photo cannot be replaced');
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select pg_temp.assert_true((select count(*)=0 from public.expert_questions),'Private questions remain private');
select pg_temp.assert_true((select count(*)=1 from storage.objects where bucket_id='community-photos'),'Members can see attached photo');
select pg_temp.denied($$select public.community_create_question('Stolen photo question','Photograph belongs to someone else','General',gen_random_uuid(),array['c1000000-0000-0000-0000-000000000001/c2000000-0000-0000-0000-000000000001.jpg'])$$);
select public.community_add_answer(:'q1','Record the time alongside each observation.','c4000000-0000-0000-0000-000000000001') as a1 \gset
select set_config('test.a1',:'a1',true);
select public.community_add_answer(:'q1','Record the time alongside each observation.','c4000000-0000-0000-0000-000000000001');
select pg_temp.assert_true((select count(*)=1 from public.community_answers),'Answer retry is idempotent');
select public.community_set_like(:'q1',true);
select public.community_set_like(:'q1',true);
select pg_temp.assert_true((select (x->>'like_count')::int=1 and (x->>'answer_count')::int=1 and (x->>'liked_by_me')::boolean from public.community_feed() x),'Counts and own like');
select pg_temp.assert_true((select count(*)=1 from public.community_feed('water','Water quality','Answered')),'Search category and answered filter');
select pg_temp.assert_true((select count(*)=0 from public.community_feed('water','General','All')),'Category narrows search');
select public.community_create_question('Another question','A second thread for testing','General',gen_random_uuid()) as q2 \gset
select set_config('test.q2',:'q2',true);
select pg_temp.denied($$select public.community_add_answer(current_setting('test.q2')::uuid,'Cross thread reply',gen_random_uuid(),current_setting('test.a1')::uuid)$$);
select pg_temp.denied($$select public.community_remove_post(current_setting('test.q1')::uuid,null,'Not an admin')$$);
select pg_temp.denied($$select public.community_block_user(auth.uid(),true,'Not an admin')$$);
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000003',true);
set local role authenticated;
select public.community_add_answer(:'q1','Thank you for sharing your observations.',gen_random_uuid(),:'a1') as reply \gset
select pg_temp.assert_true((select count(*)=0 from public.farms),'Technician cannot read farms');
select pg_temp.assert_true((select count(*)=0 from public.feed_products),'Technician cannot read app catalog');
select pg_temp.assert_true((select count(*)=1 from public.profiles),'Technician cannot read user directory');
select pg_temp.assert_true((select count(*)=1 from storage.objects where bucket_id='community-photos'),'Technician can read question photos');
select pg_temp.denied($$select public.community_block_user('c1000000-0000-0000-0000-000000000002',true,'Not admin')$$);
select pg_temp.denied($$select public.community_remove_post(current_setting('test.q1')::uuid,null,'Not admin')$$);
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.community_report(:'q1',:'a1','Misleading information','Please review');
select public.community_report(:'q1',:'a1','Misleading information','Duplicate report');
select pg_temp.assert_true((select count(*)=1 from public.community_reports),'Reports deduplicated');
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select pg_temp.assert_true((select count(*)=0 from public.community_reports),'Other reports stay private');
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select pg_temp.assert_true((select count(*)=1 from public.community_reports),'Admin sees report');
select public.community_block_user('c1000000-0000-0000-0000-000000000001',true,'Repeated inappropriate posts');
select public.community_remove_post(:'q1',:'a1','Misleading advice');
select pg_temp.assert_true((select status='REVIEWED' from public.community_reports),'Removal resolves report');
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.assert_true(not public.community_can_post(),'Posting blocked');
select pg_temp.assert_true((select count(*)=1 from public.farms),'Chat block preserves farm access');
select pg_temp.assert_true((select count(*)=2 from public.community_questions),'Blocked member can read');
select pg_temp.assert_true((select count(*)=1 from public.community_answers),'Removed answer hidden, reply preserved');
select pg_temp.denied($$select public.community_create_question('Blocked question','Details for blocked question','General',gen_random_uuid())$$);
select pg_temp.denied($$select public.community_add_answer(current_setting('test.q1')::uuid,'Blocked reply',gen_random_uuid())$$);
select pg_temp.denied($$select public.community_set_like(current_setting('test.q1')::uuid,true)$$);
select pg_temp.denied($$insert into storage.objects(bucket_id,name) values('community-photos',auth.uid()||'/c2000000-0000-0000-0000-000000000003.jpg')$$);
select pg_temp.denied($$insert into public.expert_questions(title,body,topic) values('Legacy bypass','Blocked through old app','General')$$);
select public.community_report(:'q2',null,'Spam');
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select public.community_block_user('c1000000-0000-0000-0000-000000000001',false,'Posting access restored');
select public.community_remove_post(:'q1',null,'Remove misleading discussion');
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.assert_true(public.community_can_post(),'Unblock restores posting');
select pg_temp.assert_true((select count(*)=0 from public.community_answers where question_id=:'q1'),'Removed question hides replies');
select pg_temp.assert_true((select count(*)=0 from storage.objects where bucket_id='community-photos'),'Removed question hides photo from owner too');
select pg_temp.assert_true((select count(*)=1 from public.community_feed()),'Removed question absent from feed');
reset role;
select set_config('request.jwt.claim.sub','c1000000-0000-0000-0000-000000000005',true);
set local role authenticated;
select pg_temp.assert_true((select count(*)=0 from public.community_questions),'Suspended account cannot read community');
select pg_temp.denied($$select public.community_create_question('Suspended post','This must be denied','General',gen_random_uuid())$$);
reset role;
set local role anon;
select pg_temp.denied($$select * from public.community_questions$$);
select pg_temp.denied($$select public.community_feed()$$);
reset role;
select pg_temp.assert_true((select count(*)>=4 from public.audit_logs where action like 'COMMUNITY_%'),'Moderation audited');
rollback;
\echo 'Community Q&A security checks passed.'
