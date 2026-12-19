\set ON_ERROR_STOP on
-- Unlike a create/reset inside one transaction, these records really existed
-- before reset began. Each COMMIT is intentional and regression-critical.
begin;
create function pg_temp.check_reset(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.public_rows() returns jsonb language plpgsql as $$
declare t record; result jsonb:='{}'; rows jsonb;
begin
 for t in select tablename from pg_tables where schemaname='public' order by tablename loop
  execute format('select coalesce(jsonb_agg(to_jsonb(r) order by to_jsonb(r)::text),''[]'') from public.%I r',t.tablename) into rows;
  result:=result||jsonb_build_object(t.tablename,rows);
 end loop;
 return result;
end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('af100000-0000-4000-8000-000000000001','+919700019951','{"full_name":"Committed reset owner"}'),
 ('af100000-0000-4000-8000-000000000002','+919700019952','{"full_name":"Another reset actor"}');
insert into public.farms(id,owner_user_id,name) values
 ('af200000-0000-4000-8000-000000000001','af100000-0000-4000-8000-000000000001','Committed reset farm'),
 ('af200000-0000-4000-8000-000000000002','af100000-0000-4000-8000-000000000001','Keep other farm');
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','af300000-0000-4000-8000-000000000001','farm_id','af200000-0000-4000-8000-000000000001','name','Saved pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_with_initial_costs(jsonb_build_object('id','af300000-0000-4000-8000-000000000002','farm_id','af200000-0000-4000-8000-000000000001','name','Previously deleted pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_with_initial_costs(jsonb_build_object('id','af300000-0000-4000-8000-000000000003','farm_id','af200000-0000-4000-8000-000000000002','name','Other farm pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
commit;

begin;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.edit_pond_details('af300000-0000-4000-8000-000000000001','Saved pond edited',1,'acre',5,'feet','Optional location');
insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,entered_by)
 values('af400000-0000-4000-8000-000000000001','af300000-0000-4000-8000-000000000001',current_date,5,10,auth.uid());
commit;

begin;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
-- Ordinary pond deletion retains its journal even after its pond no longer exists.
delete from public.ponds where id='af300000-0000-4000-8000-000000000002';
commit;

select pg_temp.check_reset(exists(select 1 from public.pond_activity_events where activity_type='Add' and pond_id='af300000-0000-4000-8000-000000000001'),'Committed Add activity');
select pg_temp.check_reset(exists(select 1 from public.pond_activity_events where activity_type='Edit' and pond_id='af300000-0000-4000-8000-000000000001'),'Committed Edit activity');
select pg_temp.check_reset(exists(select 1 from public.pond_activity_events where activity_type='Delete' and pond_id='af300000-0000-4000-8000-000000000002' and before_value->>'name'='Previously deleted pond'),'Normal Delete snapshot survives');
create temp table other_activity as select * from public.pond_activity_events where farm_id='af200000-0000-4000-8000-000000000002';
create temp table baseline as select pg_temp.public_rows() rows;

-- A late failure must roll back journals and business records together.
create function pg_temp.reject_delete() returns trigger language plpgsql as $$
begin raise exception 'Intentional committed reset rollback'; end $$;
create trigger reject_committed_reset before delete on public.farms for each row
 when(old.id='af200000-0000-4000-8000-000000000001') execute function pg_temp.reject_delete();
begin;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $$ begin
 begin
  perform public.reset_farm_data_cleanly('af600000-0000-4000-8000-000000000001','af200000-0000-4000-8000-000000000001','Committed reset farm');
  raise exception 'FAILED: injected failure did not run';
 exception when raise_exception then if sqlerrm<>'Intentional committed reset rollback' then raise; end if; end;
end $$;
reset role;
select pg_temp.check_reset(pg_temp.public_rows()=(select rows from baseline),'Failed reset restores every public row, including old activity and receipts');
select pg_temp.check_reset(not exists(select 1 from public.farm_reset_deletion_scope),'Failed reset leaves no deletion scope');
commit;
drop trigger reject_committed_reset on public.farms;

begin;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000002',true);
set local role authenticated;
do $$ begin
 begin
  perform public.reset_farm_data_cleanly(gen_random_uuid(),'af200000-0000-4000-8000-000000000001','Committed reset farm');
  raise exception 'FAILED: nonowner reset allowed';
 exception when insufficient_privilege then null; end;
 begin
  insert into public.farm_reset_deletion_scope values(txid_current(),'af200000-0000-4000-8000-000000000001',auth.uid());
  raise exception 'FAILED: reset scope writable by client';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
do $$ begin
 begin
  perform public.reset_farm_data_cleanly(gen_random_uuid(),'af200000-0000-4000-8000-000000000001','Wrong confirmation');
  raise exception 'FAILED: incorrect confirmation allowed';
 exception when invalid_parameter_value then null; end;
end $$;
reset role;
select pg_temp.check_reset(pg_temp.public_rows()=(select rows from baseline),'Rejected reset attempts preserve all rows');
commit;

begin;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.reset_farm_data_cleanly('af600000-0000-4000-8000-000000000001','af200000-0000-4000-8000-000000000001','Committed reset farm')->>'farm_id' fresh_farm \gset
commit;
select pg_temp.check_reset(not exists(select 1 from public.farms where id='af200000-0000-4000-8000-000000000001'),'Old farm deleted');
select pg_temp.check_reset(not exists(select 1 from public.pond_activity_events where farm_id in ('af200000-0000-4000-8000-000000000001',:'fresh_farm')),'Old, deleted-pond and reset-generated activity absent');
select pg_temp.check_reset(not exists(select 1 from public.ponds where farm_id=:'fresh_farm'),'Replacement is empty');
select pg_temp.check_reset(not exists(select 1 from public.pond_vibrio_reports where id='af400000-0000-4000-8000-000000000001'),'Saved report removed');
select pg_temp.check_reset(not exists((select * from other_activity except select * from public.pond_activity_events) union all (select * from public.pond_activity_events where farm_id='af200000-0000-4000-8000-000000000002' except select * from other_activity)),'Other farm journal unchanged');
select pg_temp.check_reset((select count(*) from public.profiles where id in ('af100000-0000-4000-8000-000000000001','af100000-0000-4000-8000-000000000002'))=2,'Accounts preserved');

begin;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','af300000-0000-4000-8000-000000000004','farm_id',:'fresh_farm','name','Saved pond edited','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
commit;
begin;
select set_config('request.jwt.claim.sub','af100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select pg_temp.check_reset(public.reset_farm_data_cleanly('af600000-0000-4000-8000-000000000001','af200000-0000-4000-8000-000000000001','Committed reset farm')->>'farm_id'=:'fresh_farm','Retry returns same farm without resetting new data');
do $$ begin
 begin
  perform public.create_pond_with_initial_costs(jsonb_build_object('farm_id','af200000-0000-4000-8000-000000000001','name','Stale write','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
  raise exception 'FAILED: retired farm accepted a new pond';
 exception when invalid_parameter_value then null; when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_reset(exists(select 1 from public.pond_activity_events where pond_id='af300000-0000-4000-8000-000000000004' and activity_type='Add'),'Future activity recorded and retry preserves it');
select pg_temp.check_reset(not exists(select 1 from public.farm_reset_deletion_scope),'Successful reset leaves no deletion scope');
select pg_temp.check_reset(not has_function_privilege('anon','public.reset_farm_data(uuid,uuid,text)','EXECUTE') and not has_function_privilege('authenticated','public.capture_pond_activity()','EXECUTE'),'RPC privileges unchanged');
commit;
select 'PASS: Committed Pond Activity reset, normal logging, rollback, isolation, retries and future writes.';
