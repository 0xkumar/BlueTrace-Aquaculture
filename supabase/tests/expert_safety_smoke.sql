\set ON_ERROR_STOP on
begin;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1000000-0000-0000-0000-000000000001','+919111111111','{"full_name":"Question owner"}'),
 ('a1000000-0000-0000-0000-000000000002','+919222222222','{"full_name":"Other farmer"}'),
 ('a1000000-0000-0000-0000-000000000003','+919333333333','{"full_name":"Technician"}'),
 ('a1000000-0000-0000-0000-000000000004','+919444444444','{"full_name":"Admin"}'),
 ('a1000000-0000-0000-0000-000000000005','+919555555555','{"full_name":"Untrusted signup","user_type":"TECHNICIAN"}');
update public.profiles set user_type='ADMIN' where id='a1000000-0000-0000-0000-000000000004';
insert into public.farms(id,name,owner_user_id) values('a2000000-0000-0000-0000-000000000001','Private farm','a1000000-0000-0000-0000-000000000001');
insert into public.feed_products(brand,product_name) values('Test','Private catalog');
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select public.set_technician_access('a1000000-0000-0000-0000-000000000003',true);
select public.save_safety_event(null,'Test published event','Owner supplied guidance',array['Approved instruction'],array['Approved precaution'],true,1) as published_id \gset
select public.save_safety_event(null,'Test draft event','Not ready',array[]::text[],array[]::text[],false,2) as draft_id \gset
do $$ begin
  begin
    perform public.set_technician_access('a1000000-0000-0000-0000-000000000001',true);
    raise exception 'Farm owner became technician';
  exception when raise_exception then if sqlerrm='Farm owner became technician' then raise; end if; end;
  begin
    perform public.save_safety_event(null,'Incomplete checklist','',array[]::text[],array[]::text[],true,1);
    raise exception 'Incomplete event published';
  exception when raise_exception then if sqlerrm='Incomplete event published' then raise; end if; end;
end $$;
reset role;

select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.expert_questions(title,body,topic) values('Preparation question','What details should I share before preparing the pond?','Pond preparation') returning id as question_id \gset
select set_config('test.question_id',:'question_id',true);
do $$ begin
  if (select count(*) from public.safety_events where title like 'Test %')<>1 then raise exception 'Draft visibility failed'; end if;
  if not exists(select 1 from public.farms) or not exists(select 1 from public.feed_products) then raise exception 'Existing farmer access regressed'; end if;
  begin
    insert into public.expert_answers(question_id,body) values(current_setting('test.question_id')::uuid,'Pretending to be an expert');
    raise exception 'Farmer answered question';
  exception when insufficient_privilege then null; end;
  begin
    perform public.set_initial_user_type('TECHNICIAN');
    raise exception 'Self assignment succeeded';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
  if exists(select 1 from public.expert_questions) then raise exception 'Question leaked to another farmer'; end if;
  begin
    insert into public.expert_questions(author_id,title,body,topic) values('a1000000-0000-0000-0000-000000000001','Forged author','Forged question details','General');
    raise exception 'Forged author accepted';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ declare t record; n bigint; begin
  if not public.is_expert_staff() or public.is_platform_admin() then raise exception 'Technician confused with admin'; end if;
  if (select count(*) from public.expert_questions)<>1 then raise exception 'Technician cannot read queue'; end if;
  if (select count(*) from public.profiles)<>1 then raise exception 'User directory leaked'; end if;
  -- Check every exposed table, including column-granted financial tables.
  for t in select c.relname from pg_class c join pg_namespace ns on ns.oid=c.relnamespace
    where ns.nspname='public' and c.relkind='r' and c.relrowsecurity
    and c.relname not in ('profiles','expert_questions','expert_answers')
  loop
    begin
      execute format('select count(*) from public.%I',t.relname) into n;
      if n<>0 then raise exception 'Technician can read %',t.relname; end if;
    exception when insufficient_privilege then null; end;
  end loop;
  begin
    insert into public.farms(owner_user_id,name) values(auth.uid(),'Bypass farm');
    raise exception 'Technician created farm';
  exception when insufficient_privilege then null; end;
  begin
    perform public.claim_farm_invitation('invented');
    raise exception 'Technician could call farm invitation RPC';
  exception when insufficient_privilege then null; end;
  begin
    perform public.set_initial_user_type('FARMER');
    raise exception 'Technician changed own role';
  exception when insufficient_privilege then null; end;
  begin
    perform public.save_safety_event(null,'Forbidden event','',array['One instruction'],array['One precaution'],true,1);
    raise exception 'Technician published event';
  exception when insufficient_privilege then null; end;
  begin
    perform public.set_technician_access('a1000000-0000-0000-0000-000000000002',true);
    raise exception 'Technician granted access';
  exception when insufficient_privilege then null; end;
  begin
    perform public.get_pond_operational_metrics('a2000000-0000-0000-0000-000000000001');
    raise exception 'Technician read pond RPC';
  exception when insufficient_privilege then null; end;
end $$;
insert into public.expert_answers(question_id,body) values(:'question_id','Please share the water test results and previous crop observations.');
reset role;

-- Even an old or manually assigned farm membership cannot bypass the role boundary.
insert into public.farm_members(farm_id,user_id,role) values('a2000000-0000-0000-0000-000000000001','a1000000-0000-0000-0000-000000000003','MANAGER');
update public.farms set owner_user_id='a1000000-0000-0000-0000-000000000003' where id='a2000000-0000-0000-0000-000000000001';
set local role authenticated;
do $$ begin
  if public.is_farm_member('a2000000-0000-0000-0000-000000000001') or exists(select 1 from public.farms) then raise exception 'Membership bypassed technician isolation'; end if;
  begin
    perform public.create_farm_invitation('a2000000-0000-0000-0000-000000000001','+919777777777','MANAGER');
    raise exception 'Technician used stale farm ownership to invite a member';
  exception when insufficient_privilege then null; end;
  begin
    perform public.request_seed_purchase('a2000000-0000-0000-0000-000000000001',null,'TIGER',100,0,null,'PER_PL',current_date,null,gen_random_uuid());
    raise exception 'Technician used stale ownership for a purchase';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
  if (select count(*) from public.expert_answers)<>1 then raise exception 'Owner cannot read answer'; end if;
end $$;
reset role;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
  if exists(select 1 from public.expert_answers) then raise exception 'Answer leaked to another user'; end if;
end $$;
reset role;

update public.profiles set status='SUSPENDED' where id='a1000000-0000-0000-0000-000000000003';
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ begin
  if exists(select 1 from public.expert_questions) or exists(select 1 from public.feed_products) then raise exception 'Suspended technician retains access'; end if;
  begin
    insert into public.expert_answers(question_id,body) values(current_setting('test.question_id')::uuid,'Suspended answer attempt');
    raise exception 'Suspended technician answered';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000004',true);
set local role authenticated;
select public.save_safety_event(:'published_id','Test published event','Unpublished now',array['Approved instruction'],array['Approved precaution'],false,1);
reset role;
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ begin
  if exists(select 1 from public.safety_events where title='Test published event') then raise exception 'Unpublished guidance still visible'; end if;
end $$;
reset role;
do $$ begin
  if (select user_type from public.profiles where id='a1000000-0000-0000-0000-000000000005')<>'FARMER' then raise exception 'Signup metadata granted technician role'; end if;
end $$;
rollback;
\echo Expert and safety authorization checks passed.
