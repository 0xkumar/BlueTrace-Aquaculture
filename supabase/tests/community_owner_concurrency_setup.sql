insert into auth.users(id,phone,raw_user_meta_data) values
 ('f1000000-0000-0000-0000-000000000001','+918844444441','{"full_name":"Race Alice"}'),
 ('f1000000-0000-0000-0000-000000000002','+918844444442','{"full_name":"Race Bob"}');
insert into public.community_questions(id,author_id,author_name,author_role,title,body,topic,request_key)
select ('f2000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,'f1000000-0000-0000-0000-000000000001','Race Alice','FARMER','Concurrent question','Concurrent question details','General',gen_random_uuid()
from generate_series(1,4) n;
insert into public.community_answers(id,question_id,author_id,author_name,author_role,body,request_key)
select ('f3000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,('f2000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,'f1000000-0000-0000-0000-000000000002','Race Bob','FARMER','Original answer',gen_random_uuid()
from generate_series(3,4) n;
