create function public.is_expert_staff() returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.profiles where id=auth.uid()
    and status='ACTIVE' and user_type in ('ADMIN','TECHNICIAN'))
$$;

create function public.has_app_data_access() returns boolean
language sql stable security definer set search_path='' as $$
  select not exists(select 1 from public.profiles where id=auth.uid() and user_type='TECHNICIAN')
$$;

create table public.expert_questions (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null default auth.uid() references public.profiles(id),
  title text not null check(char_length(trim(title)) between 5 and 160),
  body text not null check(char_length(trim(body)) between 10 and 5000),
  topic text not null check(topic in ('General','Pond preparation','Water quality','Feed & growth','Health & biosecurity','Harvest')),
  created_at timestamptz not null default now()
);
create index expert_questions_author_date on public.expert_questions(author_id,created_at desc);
create index expert_questions_date on public.expert_questions(created_at desc);
create table public.expert_answers (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null references public.expert_questions(id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles(id),
  body text not null check(char_length(trim(body)) between 10 and 8000),
  created_at timestamptz not null default now()
);
create index expert_answers_question_date on public.expert_answers(question_id,created_at);
alter table public.expert_questions enable row level security;
alter table public.expert_answers enable row level security;
create policy questions_read on public.expert_questions for select to authenticated using (
  public.is_expert_staff() or (author_id=auth.uid() and exists(
    select 1 from public.profiles where id=auth.uid() and status='ACTIVE'))
);
create policy questions_create on public.expert_questions for insert to authenticated with check (
  author_id=auth.uid() and exists(select 1 from public.profiles where id=auth.uid()
    and status='ACTIVE' and user_type in ('FARMER','BUYER','HATCHERY'))
);
create policy answers_read on public.expert_answers for select to authenticated using (
  exists(select 1 from public.expert_questions q where q.id=question_id)
);
create policy answers_create on public.expert_answers for insert to authenticated with check (
  author_id=auth.uid() and public.is_expert_staff()
);
revoke all on public.expert_questions, public.expert_answers from anon,authenticated;
grant select on public.expert_questions, public.expert_answers to authenticated;
-- Authors and timestamps are server-owned. Answers are append-only.
grant insert(title,body,topic) on public.expert_questions to authenticated;
grant insert(question_id,body) on public.expert_answers to authenticated;

create table public.safety_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check(char_length(trim(title)) between 3 and 120),
  summary text not null default '' check(char_length(summary)<=1000),
  dos text[] not null default '{}',
  donts text[] not null default '{}',
  published boolean not null default false,
  sort_order integer not null default 100 check(sort_order between 0 and 10000),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);
alter table public.safety_events enable row level security;
create policy safety_read on public.safety_events for select to authenticated using (
  public.is_platform_admin() or (published and public.has_app_data_access() and exists(
    select 1 from public.profiles where id=auth.uid() and status='ACTIVE'))
);
revoke all on public.safety_events from anon,authenticated;
grant select on public.safety_events to authenticated;

create function public.save_safety_event(p_id uuid,p_title text,p_summary text,p_dos text[],p_donts text[],p_published boolean,p_sort_order integer default 100)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid; v_before jsonb; v_after jsonb;
begin
  if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
  if p_dos is null or p_donts is null or cardinality(p_dos)>40 or cardinality(p_donts)>40
    or exists(select 1 from unnest(p_dos||p_donts) item where item is null or char_length(trim(item)) not between 3 and 1500) then
    raise exception 'Use up to 40 points per list, with 3–1500 characters per point';
  end if;
  if p_published and (cardinality(p_dos)=0 or cardinality(p_donts)=0) then
    raise exception 'Add at least one Do and one Don''t before publishing';
  end if;
  if p_id is null then
    insert into public.safety_events(title,summary,dos,donts,published,sort_order,updated_by)
    values(trim(p_title),trim(p_summary),p_dos,p_donts,p_published,p_sort_order,auth.uid()) returning id into v_id;
  else
    select to_jsonb(e) into v_before from public.safety_events e where id=p_id for update;
    if not found then raise exception 'Event not found'; end if;
    update public.safety_events set title=trim(p_title),summary=trim(p_summary),dos=p_dos,donts=p_donts,
      published=p_published,sort_order=p_sort_order,updated_at=now(),updated_by=auth.uid() where id=p_id returning id into v_id;
  end if;
  select to_jsonb(e) into v_after from public.safety_events e where id=v_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'SAFETY_EVENT_SAVED','safety_event',v_id,v_before,v_after);
  return v_id;
end $$;

create function public.set_technician_access(p_user_id uuid,p_enabled boolean) returns void
language plpgsql security definer set search_path='' as $$
declare v public.profiles;
begin
  if not public.is_platform_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
  select * into v from public.profiles where id=p_user_id for update;
  if not found or v.user_type not in ('FARMER','TECHNICIAN') or v.status<>'ACTIVE' or p_user_id=auth.uid() or p_enabled is null then
    raise exception 'Choose an active, dedicated technician account';
  end if;
  if p_enabled and (
    exists(select 1 from public.farms where owner_user_id=p_user_id)
    or exists(select 1 from public.farm_members where user_id=p_user_id and status<>'REMOVED')
    or exists(select 1 from public.buyer_profiles where user_id=p_user_id)
    or exists(select 1 from public.hatchery_profiles where user_id=p_user_id)
    or exists(select 1 from public.buyer_join_requests where applicant_user_id=p_user_id)
    or exists(select 1 from public.hatchery_join_requests where applicant_user_id=p_user_id)
  ) then raise exception 'Use a separate account without a farm or business registration'; end if;
  update public.profiles set user_type=case when p_enabled then 'TECHNICIAN'::public.user_type else 'FARMER'::public.user_type end where id=p_user_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
  values(auth.uid(),'TECHNICIAN_ACCESS_CHANGED','profile',p_user_id,
    jsonb_build_object('user_type',v.user_type),jsonb_build_object('user_type',case when p_enabled then 'TECHNICIAN' else 'FARMER' end));
end $$;

create or replace function public.set_initial_user_type(p_type public.user_type) returns public.profiles
language plpgsql security definer set search_path='' as $$
declare v public.profiles;
begin
  if p_type is null or p_type not in ('FARMER','BUYER','HATCHERY') then raise exception 'Invalid role' using errcode='42501'; end if;
  select * into v from public.profiles where id=auth.uid() for update;
  if not found then raise exception 'Profile not found'; end if;
  if v.user_type in ('ADMIN','TECHNICIAN') or v.status<>'ACTIVE' then raise exception 'Role is managed by Admin' using errcode='42501'; end if;
  if exists(select 1 from public.farms where owner_user_id=auth.uid())
    or exists(select 1 from public.farm_members where user_id=auth.uid() and status='ACTIVE')
    or exists(select 1 from public.buyer_profiles where user_id=auth.uid())
    or exists(select 1 from public.hatchery_profiles where user_id=auth.uid())
    or exists(select 1 from public.hatchery_join_requests where applicant_user_id=auth.uid())
    or exists(select 1 from public.buyer_join_requests where applicant_user_id=auth.uid()) then
    raise exception 'Role is locked after business setup';
  end if;
  update public.profiles set user_type=p_type where id=auth.uid() returning * into v;
  return v;
end $$;

revoke all on function public.is_expert_staff(), public.has_app_data_access(),
  public.save_safety_event(uuid,text,text,text[],text[],boolean,integer), public.set_technician_access(uuid,boolean) from public,anon;
grant execute on function public.is_expert_staff(), public.has_app_data_access(),
  public.save_safety_event(uuid,text,text,text[],text[],boolean,integer), public.set_technician_access(uuid,boolean) to authenticated;

-- Owner-authored guidance starts as a draft; no chemical doses are invented.
insert into public.safety_events(title,summary,sort_order)
values('Pond Preparation','Add your approved pond preparation Do''s and Don''ts here.',10);
