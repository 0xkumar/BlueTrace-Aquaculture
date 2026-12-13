-- Community Q&A is separate from legacy private expert_questions.
create function public.community_member() returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.profiles where id=auth.uid() and status='ACTIVE')
$$;
create table public.community_restrictions (
 user_id uuid primary key references public.profiles(id), reason text not null check(length(trim(reason)) between 3 and 500),
 blocked_at timestamptz not null default now(), blocked_by uuid not null references public.profiles(id)
);
alter table public.community_restrictions enable row level security;
create policy community_restrictions_read on public.community_restrictions for select to authenticated
 using(public.is_platform_admin() or (user_id=auth.uid() and public.community_member()));
create function public.community_can_post() returns boolean language sql stable security definer set search_path='' as $$
 select public.community_member() and not exists(select 1 from public.community_restrictions where user_id=auth.uid())
$$;
create function public.community_assert_posting() returns void language plpgsql security definer set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,27001));
 if not public.community_can_post() then raise exception 'Posting is unavailable for this account' using errcode='42501'; end if;
end $$;
create table public.community_questions (
 id uuid primary key default gen_random_uuid(), author_id uuid not null references public.profiles(id),
 author_name text not null, author_role text not null,
 title text not null check(length(trim(title)) between 5 and 160),
 body text not null check(length(trim(body)) between 10 and 5000),
 topic text not null check(topic in ('General','Pond preparation','Water quality','Feed & growth','Health & biosecurity','Harvest')),
 created_at timestamptz not null default now(), removed_at timestamptz, removed_by uuid references public.profiles(id), removal_reason text,
 request_key uuid not null unique
);
create index community_questions_date on public.community_questions(created_at desc,id);
create index community_questions_search on public.community_questions using gin(to_tsvector('simple',title||' '||body));
create table public.community_answers (
 id uuid primary key default gen_random_uuid(), question_id uuid not null references public.community_questions(id),
 parent_answer_id uuid, author_id uuid not null references public.profiles(id), author_name text not null, author_role text not null,
 body text not null check(length(trim(body)) between 2 and 8000), created_at timestamptz not null default now(),
 removed_at timestamptz, removed_by uuid references public.profiles(id), removal_reason text,
 request_key uuid not null unique, unique(id,question_id),
 foreign key(parent_answer_id,question_id) references public.community_answers(id,question_id)
);
create index community_answers_thread on public.community_answers(question_id,created_at,id);
create table public.community_photos (
 id uuid primary key default gen_random_uuid(), question_id uuid not null references public.community_questions(id),
 object_path text not null unique, sort_order integer not null check(sort_order between 0 and 2)
);
create index community_photos_question on public.community_photos(question_id);
create table public.community_likes (
 question_id uuid not null references public.community_questions(id), user_id uuid not null references public.profiles(id),
 created_at timestamptz not null default now(), primary key(question_id,user_id)
);
create table public.community_reports (
 id uuid primary key default gen_random_uuid(), question_id uuid not null references public.community_questions(id),
 answer_id uuid, reporter_id uuid not null references public.profiles(id),
 reason text not null check(reason in ('Misleading information','Abuse or harassment','Spam','Other')),
 details text not null default '' check(length(details)<=1000), created_at timestamptz not null default now(),
 status text not null default 'OPEN' check(status in ('OPEN','REVIEWED')),
 reviewed_at timestamptz, reviewed_by uuid references public.profiles(id),
 foreign key(answer_id,question_id) references public.community_answers(id,question_id)
);
create unique index community_report_question_once on public.community_reports(question_id,reporter_id) where answer_id is null;
create unique index community_report_answer_once on public.community_reports(answer_id,reporter_id) where answer_id is not null;
create index community_reports_open on public.community_reports(status,created_at desc);

alter table public.community_questions enable row level security;
alter table public.community_answers enable row level security;
alter table public.community_photos enable row level security;
alter table public.community_likes enable row level security;
alter table public.community_reports enable row level security;
create policy community_questions_read on public.community_questions for select to authenticated
 using(public.community_member() and (removed_at is null or public.is_platform_admin()));
create policy community_answers_read on public.community_answers for select to authenticated
 using(public.community_member() and (public.is_platform_admin() or (removed_at is null and exists(
 select 1 from public.community_questions q where q.id=question_id and q.removed_at is null))));
create policy community_photos_read on public.community_photos for select to authenticated
 using(public.community_member() and exists(select 1 from public.community_questions q where q.id=question_id));
create policy community_likes_read on public.community_likes for select to authenticated
 using(public.community_member() and exists(select 1 from public.community_questions q where q.id=question_id));
create policy community_reports_read on public.community_reports for select to authenticated
 using(public.is_platform_admin() or (public.community_member() and reporter_id=auth.uid()));
revoke all on public.community_questions,public.community_answers,public.community_photos,public.community_likes,public.community_reports,public.community_restrictions from anon,authenticated;
grant select on public.community_questions,public.community_answers,public.community_photos,public.community_likes,public.community_reports,public.community_restrictions to authenticated;

create function public.community_create_question(p_title text,p_body text,p_topic text,p_request_key uuid,p_photos text[] default '{}')
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_existing public.community_questions; v_profile public.profiles; v_path text; v_index int:=0;
begin
 perform public.community_assert_posting();
 if p_request_key is null or p_title is null or p_body is null or p_topic is null or p_photos is null or cardinality(p_photos)>3
 then raise exception 'Check question and photos'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,27002));
 select * into v_existing from public.community_questions where request_key=p_request_key;
 if found then
  if v_existing.author_id<>auth.uid() or v_existing.title<>trim(p_title) or v_existing.body<>trim(p_body) or v_existing.topic<>p_topic
   then raise exception 'Question request already used'; end if;
  return v_existing.id;
 end if;
 select * into v_profile from public.profiles where id=auth.uid();
 insert into public.community_questions(author_id,author_name,author_role,title,body,topic,request_key)
 values(auth.uid(),coalesce(nullif(trim(v_profile.full_name),''),'Community member'),v_profile.user_type::text,trim(p_title),trim(p_body),p_topic,p_request_key) returning id into v_id;
 foreach v_path in array p_photos loop
  if v_path is null or v_path !~ ('^'||auth.uid()::text||'/[0-9a-f-]{36}\.(jpg|png|webp)$') or not exists(
   select 1 from storage.objects where bucket_id='community-photos' and name=v_path)
   then raise exception 'Upload your own photograph before attaching it'; end if;
  insert into public.community_photos(question_id,object_path,sort_order) values(v_id,v_path,v_index);
  v_index:=v_index+1;
 end loop;
 return v_id;
end $$;

create function public.community_add_answer(p_question_id uuid,p_body text,p_request_key uuid,p_parent_answer_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_profile public.profiles; v_existing public.community_answers;
begin
 perform public.community_assert_posting();
 if p_request_key is null or p_body is null then raise exception 'Write an answer'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,27003));
 if not exists(select 1 from public.community_questions where id=p_question_id and removed_at is null) then raise exception 'Question unavailable'; end if;
 if p_parent_answer_id is not null and not exists(select 1 from public.community_answers where id=p_parent_answer_id
  and question_id=p_question_id and removed_at is null and parent_answer_id is null) then raise exception 'Choose a visible answer in this thread'; end if;
 select * into v_existing from public.community_answers where request_key=p_request_key;
 if found then
  if v_existing.author_id<>auth.uid() or v_existing.question_id<>p_question_id or v_existing.body<>trim(p_body)
    or v_existing.parent_answer_id is distinct from p_parent_answer_id then raise exception 'Answer request already used'; end if;
  return v_existing.id;
 end if;
 select * into v_profile from public.profiles where id=auth.uid();
 insert into public.community_answers(question_id,parent_answer_id,author_id,author_name,author_role,body,request_key)
 values(p_question_id,p_parent_answer_id,auth.uid(),coalesce(nullif(trim(v_profile.full_name),''),'Community member'),v_profile.user_type::text,trim(p_body),p_request_key) returning id into v_id;
 return v_id;
end $$;
create function public.community_set_like(p_question_id uuid,p_liked boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 perform public.community_assert_posting();
 if p_liked is null or not exists(select 1 from public.community_questions where id=p_question_id and removed_at is null) then raise exception 'Question unavailable'; end if;
 if p_liked then insert into public.community_likes(question_id,user_id) values(p_question_id,auth.uid()) on conflict do nothing;
 else delete from public.community_likes where question_id=p_question_id and user_id=auth.uid(); end if;
end $$;
create function public.community_report(p_question_id uuid,p_answer_id uuid,p_reason text,p_details text default '')
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.community_member() then raise exception 'Sign in to report' using errcode='42501'; end if;
 if not exists(select 1 from public.community_questions where id=p_question_id and removed_at is null)
  or (p_answer_id is not null and not exists(select 1 from public.community_answers where id=p_answer_id and question_id=p_question_id and removed_at is null))
  then raise exception 'Post unavailable'; end if;
 insert into public.community_reports(question_id,answer_id,reporter_id,reason,details)
 values(p_question_id,p_answer_id,auth.uid(),p_reason,trim(coalesce(p_details,''))) on conflict do nothing;
end $$;

create function public.community_remove_post(p_question_id uuid,p_answer_id uuid,p_reason text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_reason is null or length(trim(p_reason)) not between 3 and 500 then raise exception 'Add a moderation reason'; end if;
 if p_answer_id is null then
  update public.community_questions set removed_at=now(),removed_by=auth.uid(),removal_reason=trim(p_reason) where id=p_question_id and removed_at is null;
 else
  update public.community_answers set removed_at=now(),removed_by=auth.uid(),removal_reason=trim(p_reason) where id=p_answer_id and question_id=p_question_id and removed_at is null;
 end if;
 if not found then raise exception 'Post unavailable or already removed'; end if;
 update public.community_reports set status='REVIEWED',reviewed_at=now(),reviewed_by=auth.uid()
 where question_id=p_question_id and (p_answer_id is null or answer_id=p_answer_id);
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
 values(auth.uid(),'COMMUNITY_POST_REMOVED',case when p_answer_id is null then 'community_question' else 'community_answer' end,
 coalesce(p_answer_id,p_question_id),jsonb_build_object('reason',trim(p_reason),'question_id',p_question_id));
end $$;
create function public.community_block_user(p_user_id uuid,p_blocked boolean,p_reason text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_blocked is null or p_reason is null or length(trim(p_reason)) not between 3 and 500 then raise exception 'Add a moderation reason'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and user_type<>'ADMIN') then raise exception 'Choose a community member'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user_id::text,27001));
 if p_blocked then insert into public.community_restrictions(user_id,reason,blocked_by) values(p_user_id,trim(p_reason),auth.uid())
 on conflict(user_id) do update set reason=excluded.reason,blocked_by=excluded.blocked_by,blocked_at=now();
 else delete from public.community_restrictions where user_id=p_user_id; end if;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
 values(auth.uid(),'COMMUNITY_POSTING_ACCESS_CHANGED','profile',p_user_id,jsonb_build_object('blocked',p_blocked,'reason',trim(p_reason)));
end $$;
create function public.community_review_report(p_report_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 update public.community_reports set status='REVIEWED',reviewed_at=now(),reviewed_by=auth.uid() where id=p_report_id and status='OPEN';
 if not found then raise exception 'Report already reviewed or unavailable'; end if;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'COMMUNITY_REPORT_REVIEWED','community_report',p_report_id);
end $$;

create function public.community_feed(p_search text default '',p_topic text default '',p_filter text default 'All',p_offset int default 0,p_limit int default 30,p_id uuid default null)
returns setof jsonb language sql stable security invoker set search_path='' as $$
 select to_jsonb(q)-'request_key'-'removed_by'-'removal_reason'-'removed_at'
 ||jsonb_build_object('answer_count',(select count(*) from public.community_answers a where a.question_id=q.id and a.removed_at is null),
 'like_count',(select count(*) from public.community_likes l where l.question_id=q.id),
 'liked_by_me',exists(select 1 from public.community_likes l where l.question_id=q.id and l.user_id=auth.uid()),
 'photos',coalesce((select jsonb_agg(p.object_path order by p.sort_order) from public.community_photos p where p.question_id=q.id),'[]'::jsonb))
 from public.community_questions q where q.removed_at is null
 and (p_id is null or q.id=p_id) and (coalesce(p_topic,'')='' or q.topic=p_topic)
 and (coalesce(trim(p_search),'')='' or to_tsvector('simple',q.title||' '||q.body) @@ websearch_to_tsquery('simple',p_search))
 and (p_filter='All' or (p_filter='My posts' and q.author_id=auth.uid())
 or (p_filter='Answered' and exists(select 1 from public.community_answers a where a.question_id=q.id and a.removed_at is null))
 or (p_filter='Unanswered' and not exists(select 1 from public.community_answers a where a.question_id=q.id and a.removed_at is null)))
 order by q.created_at desc,q.id desc limit least(greatest(coalesce(p_limit,30),1),100) offset greatest(coalesce(p_offset,0),0)
$$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('community-photos','community-photos',false,5242880,array['image/jpeg','image/png','image/webp']);
create function public.community_photo_unattached(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select not exists(select 1 from public.community_photos where object_path=p_path)
$$;
create function public.community_photo_visible(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select public.community_member() and (
 public.is_platform_admin() or exists(select 1 from public.community_photos p join public.community_questions q on q.id=p.question_id where p.object_path=p_path and q.removed_at is null)
 or (split_part(p_path,'/',1)=auth.uid()::text and public.community_photo_unattached(p_path)))
$$;
-- Technicians may access Q&A attachments, while other storage stays excluded.
alter policy technician_exclusion on storage.objects using(public.has_app_data_access() or bucket_id='community-photos')
 with check(public.has_app_data_access() or bucket_id='community-photos');
create policy community_photo_read on storage.objects for select to authenticated
 using(bucket_id='community-photos' and public.community_photo_visible(name));
create policy community_photo_upload on storage.objects for insert to authenticated
 with check(bucket_id='community-photos' and public.community_can_post() and name ~ ('^'||auth.uid()::text||'/[0-9a-f-]{36}\.(jpg|png|webp)$'));
create policy community_photo_cleanup on storage.objects for delete to authenticated
 using(bucket_id='community-photos' and public.community_member() and split_part(name,'/',1)=auth.uid()::text and public.community_photo_unattached(name));

revoke all on function public.community_member(),public.community_can_post(),public.community_assert_posting(),public.community_photo_unattached(text),public.community_photo_visible(text),
 public.community_create_question(text,text,text,uuid,text[]),public.community_add_answer(uuid,text,uuid,uuid),public.community_set_like(uuid,boolean),
 public.community_report(uuid,uuid,text,text),public.community_remove_post(uuid,uuid,text),public.community_block_user(uuid,boolean,text),
 public.community_review_report(uuid),public.community_feed(text,text,text,int,int,uuid) from public,anon,authenticated;
grant execute on function public.community_member(),public.community_can_post(),public.community_photo_unattached(text),public.community_photo_visible(text),
 public.community_create_question(text,text,text,uuid,text[]),public.community_add_answer(uuid,text,uuid,uuid),public.community_set_like(uuid,boolean),
 public.community_report(uuid,uuid,text,text),public.community_remove_post(uuid,uuid,text),public.community_block_user(uuid,boolean,text),
 public.community_review_report(uuid),public.community_feed(text,text,text,int,int,uuid) to authenticated;

-- Old app versions cannot bypass a community posting block through the private inbox.
create policy community_posting_block on public.expert_questions as restrictive for insert to authenticated
 with check(public.community_can_post());
create policy community_posting_block on public.expert_answers as restrictive for insert to authenticated
 with check(public.community_can_post());
