-- Author actions are serialized with incoming replies and never erase history.
alter table public.community_questions
 add column if not exists revision integer not null default 1,
 add column if not exists updated_at timestamptz,
 add column if not exists first_replied_at timestamptz;
alter table public.community_answers
 add column if not exists revision integer not null default 1,
 add column if not exists updated_at timestamptz,
 add column if not exists first_replied_at timestamptz;

update public.community_questions q set first_replied_at=a.first_reply
from (select question_id,min(created_at) first_reply from public.community_answers group by question_id) a
where q.id=a.question_id and q.first_replied_at is null;
update public.community_answers a set first_replied_at=r.first_reply
from (select parent_answer_id,min(created_at) first_reply from public.community_answers
 where parent_answer_id is not null group by parent_answer_id) r
where a.id=r.parent_answer_id and a.first_replied_at is null;
create index if not exists community_answers_parent on public.community_answers(parent_answer_id)
 where parent_answer_id is not null;

create or replace function public.community_lock_replied_posts() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 -- All author edits/deletions and all incoming replies lock this same row first.
 perform 1 from public.community_questions where id=new.question_id and removed_at is null for update;
 if not found then raise exception 'Question unavailable'; end if;
 if new.parent_answer_id is not null then
  perform 1 from public.community_answers where id=new.parent_answer_id
   and question_id=new.question_id and removed_at is null for update;
  if not found then raise exception 'Choose a visible reply in this discussion'; end if;
 end if;
 update public.community_questions set first_replied_at=coalesce(first_replied_at,clock_timestamp())
 where id=new.question_id;
 if new.parent_answer_id is not null then
  update public.community_answers set first_replied_at=coalesce(first_replied_at,clock_timestamp())
  where id=new.parent_answer_id;
 end if;
 return new;
end $$;
drop trigger if exists community_lock_replied_posts on public.community_answers;
create trigger community_lock_replied_posts before insert on public.community_answers
 for each row execute function public.community_lock_replied_posts();
revoke all on function public.community_lock_replied_posts() from public,anon,authenticated;

create or replace function public.community_add_answer(p_question_id uuid,p_body text,p_request_key uuid,p_parent_answer_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_profile public.profiles; v_existing public.community_answers;
begin
 perform public.community_assert_posting();
 if p_request_key is null or p_body is null then raise exception 'Write a reply'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_request_key::text,27003));
 select * into v_existing from public.community_answers where request_key=p_request_key;
 if found then
  if v_existing.author_id<>auth.uid() or v_existing.question_id<>p_question_id or v_existing.body<>trim(p_body)
   or v_existing.parent_answer_id is distinct from p_parent_answer_id then raise exception 'Answer request already used'; end if;
  return v_existing.id;
 end if;
 -- The insertion trigger validates and locks the question and any direct parent.
 select * into v_profile from public.profiles where id=auth.uid();
 insert into public.community_answers(question_id,parent_answer_id,author_id,author_name,author_role,body,request_key)
 values(p_question_id,p_parent_answer_id,auth.uid(),coalesce(nullif(trim(v_profile.full_name),''),'Community member'),v_profile.user_type::text,trim(p_body),p_request_key)
 returning id into v_id;
 return v_id;
end $$;

create or replace function public.community_edit_post(
 p_question_id uuid,p_answer_id uuid,p_body text,p_expected_revision integer,
 p_title text default null,p_topic text default null
) returns void language plpgsql security definer set search_path='' as $$
declare v_q public.community_questions; v_a public.community_answers;
begin
 perform public.community_assert_posting();
 if p_expected_revision is null or p_expected_revision<1 then raise exception 'Reload the discussion before editing'; end if;
 select * into v_q from public.community_questions where id=p_question_id for update;
 if not found or v_q.removed_at is not null then raise exception 'Question unavailable'; end if;
 if p_answer_id is null then
  if v_q.author_id<>auth.uid() then raise exception 'Only the author can edit this question' using errcode='42501'; end if;
  if p_title is null or length(trim(p_title)) not between 5 and 160 or p_body is null
   or length(trim(p_body)) not between 10 and 5000 or p_topic is null
   or p_topic not in ('General','Pond preparation','Water quality','Feed & growth','Health & biosecurity','Harvest')
   then raise exception 'Check the question text and category'; end if;
  -- An unchanged retry after a lost response succeeds without another write.
  if v_q.revision=p_expected_revision+1 and v_q.title=trim(p_title) and v_q.body=trim(p_body) and v_q.topic=p_topic then return; end if;
  if v_q.first_replied_at is not null or exists(select 1 from public.community_answers where question_id=p_question_id)
   then raise exception 'This question has received a reply and can no longer be edited or deleted'; end if;
  if v_q.revision<>p_expected_revision then raise exception 'This question changed. Reload before editing again' using errcode='40001'; end if;
  update public.community_questions set title=trim(p_title),body=trim(p_body),topic=p_topic,
   revision=revision+1,updated_at=clock_timestamp() where id=p_question_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json)
   values(auth.uid(),'COMMUNITY_AUTHOR_EDIT','community_question',p_question_id,to_jsonb(v_q));
 else
  select * into v_a from public.community_answers where id=p_answer_id and question_id=p_question_id for update;
  if not found or v_a.removed_at is not null then raise exception 'Reply unavailable'; end if;
  if v_a.author_id<>auth.uid() then raise exception 'Only the author can edit this reply' using errcode='42501'; end if;
  if p_body is null or length(trim(p_body)) not between 2 and 8000 then raise exception 'Write a reply of 2–8000 characters'; end if;
  if v_a.revision=p_expected_revision+1 and v_a.body=trim(p_body) then return; end if;
  if v_a.first_replied_at is not null or exists(select 1 from public.community_answers where parent_answer_id=p_answer_id)
   then raise exception 'This reply has received a direct reply and can no longer be edited or deleted'; end if;
  if v_a.revision<>p_expected_revision then raise exception 'This reply changed. Reload before editing again' using errcode='40001'; end if;
  update public.community_answers set body=trim(p_body),revision=revision+1,updated_at=clock_timestamp() where id=p_answer_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json)
   values(auth.uid(),'COMMUNITY_AUTHOR_EDIT','community_answer',p_answer_id,to_jsonb(v_a));
 end if;
end $$;

create or replace function public.community_delete_own_post(p_question_id uuid,p_answer_id uuid,p_expected_revision integer)
returns void language plpgsql security definer set search_path='' as $$
declare v_q public.community_questions; v_a public.community_answers;
begin
 perform public.community_assert_posting();
 if p_expected_revision is null or p_expected_revision<1 then raise exception 'Reload the discussion before deleting'; end if;
 select * into v_q from public.community_questions where id=p_question_id for update;
 if not found then raise exception 'Question unavailable'; end if;
 if p_answer_id is null then
  if v_q.author_id<>auth.uid() then raise exception 'Only the author can delete this question' using errcode='42501'; end if;
  if v_q.removed_at is not null and v_q.removed_by=auth.uid() and v_q.removal_reason='Deleted by author'
   and v_q.revision=p_expected_revision+1 then return; end if;
  if v_q.removed_at is not null then raise exception 'Question unavailable'; end if;
  if v_q.first_replied_at is not null or exists(select 1 from public.community_answers where question_id=p_question_id)
   then raise exception 'This question has received a reply and can no longer be edited or deleted'; end if;
  if v_q.revision<>p_expected_revision then raise exception 'This question changed. Reload before deleting' using errcode='40001'; end if;
  update public.community_questions set removed_at=clock_timestamp(),removed_by=auth.uid(),removal_reason='Deleted by author',
   revision=revision+1,updated_at=clock_timestamp() where id=p_question_id;
 else
  if v_q.removed_at is not null then raise exception 'Question unavailable'; end if;
  select * into v_a from public.community_answers where id=p_answer_id and question_id=p_question_id for update;
  if not found then raise exception 'Reply unavailable'; end if;
  if v_a.author_id<>auth.uid() then raise exception 'Only the author can delete this reply' using errcode='42501'; end if;
  if v_a.removed_at is not null and v_a.removed_by=auth.uid() and v_a.removal_reason='Deleted by author'
   and v_a.revision=p_expected_revision+1 then return; end if;
  if v_a.removed_at is not null then raise exception 'Reply unavailable'; end if;
  if v_a.first_replied_at is not null or exists(select 1 from public.community_answers where parent_answer_id=p_answer_id)
   then raise exception 'This reply has received a direct reply and can no longer be edited or deleted'; end if;
  if v_a.revision<>p_expected_revision then raise exception 'This reply changed. Reload before deleting' using errcode='40001'; end if;
  update public.community_answers set removed_at=clock_timestamp(),removed_by=auth.uid(),removal_reason='Deleted by author',
   revision=revision+1,updated_at=clock_timestamp() where id=p_answer_id;
 end if;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
 values(auth.uid(),'COMMUNITY_AUTHOR_DELETE',case when p_answer_id is null then 'community_question' else 'community_answer' end,coalesce(p_answer_id,p_question_id));
end $$;

create or replace function public.community_report(p_question_id uuid,p_answer_id uuid,p_reason text,p_details text default '')
returns void language plpgsql security definer set search_path='' as $$
declare v_author uuid;
begin
 if not public.community_member() then raise exception 'Sign in to report' using errcode='42501'; end if;
 select author_id into v_author from public.community_questions where id=p_question_id and removed_at is null;
 if not found then raise exception 'Post unavailable'; end if;
 if p_answer_id is not null then
  select author_id into v_author from public.community_answers where id=p_answer_id and question_id=p_question_id and removed_at is null;
  if not found then raise exception 'Post unavailable'; end if;
 end if;
 if v_author=auth.uid() then raise exception 'You cannot report your own content' using errcode='42501'; end if;
 insert into public.community_reports(question_id,answer_id,reporter_id,reason,details)
 values(p_question_id,p_answer_id,auth.uid(),p_reason,trim(coalesce(p_details,''))) on conflict do nothing;
end $$;

revoke all on function public.community_edit_post(uuid,uuid,text,integer,text,text),
 public.community_delete_own_post(uuid,uuid,integer) from public,anon,authenticated;
grant execute on function public.community_edit_post(uuid,uuid,text,integer,text,text),
 public.community_delete_own_post(uuid,uuid,integer) to authenticated;
-- Reassert existing RPC grants for rerunnable installation.
revoke all on function public.community_add_answer(uuid,text,uuid,uuid),public.community_report(uuid,uuid,text,text) from public,anon;
grant execute on function public.community_add_answer(uuid,text,uuid,uuid),public.community_report(uuid,uuid,text,text) to authenticated;
