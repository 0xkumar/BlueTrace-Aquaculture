insert into auth.users(id,phone,raw_user_meta_data) values
 ('e0000000-0000-0000-0000-000000000001','+918800000001','{"full_name":"Legacy author"}');
insert into public.community_questions(id,author_id,author_name,author_role,title,body,topic,request_key)
values('e0000000-0000-0000-0000-000000000002','e0000000-0000-0000-0000-000000000001','Legacy author','FARMER','Older question','Older question details','General',gen_random_uuid());
insert into public.community_answers(id,question_id,author_id,author_name,author_role,body,request_key,removed_at)
values('e0000000-0000-0000-0000-000000000003','e0000000-0000-0000-0000-000000000002','e0000000-0000-0000-0000-000000000001','Legacy author','FARMER','Older answer',gen_random_uuid(),now());
insert into public.community_answers(id,question_id,parent_answer_id,author_id,author_name,author_role,body,request_key,removed_at)
values('e0000000-0000-0000-0000-000000000004','e0000000-0000-0000-0000-000000000002','e0000000-0000-0000-0000-000000000003','e0000000-0000-0000-0000-000000000001','Legacy author','FARMER','Older direct reply',gen_random_uuid(),now());
update public.community_questions set removed_at=now(),removed_by=author_id,removal_reason='Legacy fixture'
 where id='e0000000-0000-0000-0000-000000000002';
