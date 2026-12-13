\set ON_ERROR_STOP on
begin;
create function pg_temp.check_reset(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('fafa1000-0000-0000-0000-000000000001','+919700009701','{"full_name":"Reset owner"}'),
 ('fafa1000-0000-0000-0000-000000000002','+919700009702','{"full_name":"Reset manager","user_type":"MANAGER"}'),
 ('fafa1000-0000-0000-0000-000000000003','+919700009703','{"full_name":"Historical worker","user_type":"WORKER"}');
insert into public.farms(id,name,owner_user_id) values
 ('fafa2000-0000-0000-0000-000000000001','Reset farm','fafa1000-0000-0000-0000-000000000001'),
 ('fafa2000-0000-0000-0000-000000000002','Untouched farm','fafa1000-0000-0000-0000-000000000001');
-- Reproduce a real farm with repeated closed names and a current replacement.
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,status,created_at,created_by) values
 ('fafa3000-0000-0000-0000-000000000001','fafa2000-0000-0000-0000-000000000001','Pond A','VANNAMEI',1,'acre',4,'feet','CLOSED','2026-01-01','fafa1000-0000-0000-0000-000000000001'),
 ('fafa3000-0000-0000-0000-000000000002','fafa2000-0000-0000-0000-000000000001','Pond A','VANNAMEI',2,'acre',5,'feet','ACTIVE','2026-02-01','fafa1000-0000-0000-0000-000000000001'),
 ('fafa3000-0000-0000-0000-000000000003','fafa2000-0000-0000-0000-000000000001',' pond a ','VANNAMEI',3,'acre',6,'feet','CLOSED','2026-03-01','fafa1000-0000-0000-0000-000000000001'),
 ('fafa3000-0000-0000-0000-000000000004','fafa2000-0000-0000-0000-000000000001','Closed only','VANNAMEI',1,'acre',4,'feet','CLOSED','2026-01-01','fafa1000-0000-0000-0000-000000000001'),
 ('fafa3000-0000-0000-0000-000000000005','fafa2000-0000-0000-0000-000000000001','Closed only','VANNAMEI',2,'acre',5,'feet','CLOSED','2026-02-01','fafa1000-0000-0000-0000-000000000001'),
 ('fafa3000-0000-0000-0000-000000000006','fafa2000-0000-0000-0000-000000000001','Ready pond','VANNAMEI',1,'acre',4,'feet','ACTIVE','2026-02-01','fafa1000-0000-0000-0000-000000000001');
insert into public.farm_members(id,farm_id,user_id,role,default_permission_level) values
 ('fafa4000-0000-0000-0000-000000000001','fafa2000-0000-0000-0000-000000000001','fafa1000-0000-0000-0000-000000000002','MANAGER','READ'),
 ('fafa4000-0000-0000-0000-000000000002','fafa2000-0000-0000-0000-000000000001','fafa1000-0000-0000-0000-000000000003','WORKER','WRITE');
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('fafa4000-0000-0000-0000-000000000001','fafa3000-0000-0000-0000-000000000001','WRITE'),
 ('fafa4000-0000-0000-0000-000000000001','fafa3000-0000-0000-0000-000000000002','READ'),
 ('fafa4000-0000-0000-0000-000000000002','fafa3000-0000-0000-0000-000000000001','WRITE');
insert into public.farm_invitations(farm_id,mobile,role,pond_ids,permission_level,invited_by,invite_code) values
 ('fafa2000-0000-0000-0000-000000000001','+919700009704','WORKER',array['fafa3000-0000-0000-0000-000000000001']::uuid[],'WRITE','fafa1000-0000-0000-0000-000000000001','historical-scope-code');
-- Reproduce a duplicate archived ancestor left by the previous app reset.
insert into public.farms(id,name,owner_user_id) values
 ('fafa2000-0000-0000-0000-000000000003','Reset farm','fafa1000-0000-0000-0000-000000000001');
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('fafa3000-0000-0000-0000-000000000020','fafa2000-0000-0000-0000-000000000003','Archived pond','VANNAMEI',1,'acre',5,'feet','fafa1000-0000-0000-0000-000000000001');
insert into public.farm_reset_requests(id,previous_farm_id,new_farm_id,entered_by,confirmation) values
 ('fafa5000-0000-0000-0000-000000000020','fafa2000-0000-0000-0000-000000000003','fafa2000-0000-0000-0000-000000000001','fafa1000-0000-0000-0000-000000000001','Reset farm');
update public.farms set archived_at=now() where id='fafa2000-0000-0000-0000-000000000003';
select set_config('request.jwt.claim.sub','fafa1000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.check_reset((public.preview_farm_reset('fafa2000-0000-0000-0000-000000000001')->>'ponds')::int=6,'Preview counts every version being deleted');
do $$ begin
 begin
  perform public.reset_farm_data(gen_random_uuid(),'fafa2000-0000-0000-0000-000000000001','wrong');
  raise exception 'FAILED: wrong confirmation accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_reset((select count(*)=6 from public.ponds where farm_id='fafa2000-0000-0000-0000-000000000001'),'Failed confirmation changes nothing');
select public.reset_farm_data_completely('fafa5000-0000-0000-0000-000000000001','fafa2000-0000-0000-0000-000000000001','Reset farm') new_farm \gset
select pg_temp.check_reset((public.preview_farm_reset(:'new_farm')->>'ponds')::int=0,'Reset leaves no copied pond setup');
select pg_temp.check_reset(jsonb_array_length(public.get_inventory_stock(:'new_farm'))=0,'Fresh Store is empty');
select pg_temp.check_reset(public.reset_farm_data('fafa5000-0000-0000-0000-000000000001','fafa2000-0000-0000-0000-000000000001','Reset farm')=:'new_farm'::uuid,'Retry returns same farm');
select set_config('test.reset_farm',:'new_farm',true);
select set_config('request.jwt.claim.sub','fafa1000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.reset_farm_data(gen_random_uuid(),current_setting('test.reset_farm')::uuid,'Reset farm');
  raise exception 'FAILED: manager reset farm';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','fafa1000-0000-0000-0000-000000000001',true);
do $$ begin
 begin
  perform public.reset_farm_data('fafa5000-0000-0000-0000-000000000001',null,null);
  raise exception 'FAILED: changed retry accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.reset_farm_data(gen_random_uuid(),'fafa2000-0000-0000-0000-000000000001','Reset farm');
  raise exception 'FAILED: stale farm reset again';
 exception when insufficient_privilege then null; end;
end $$;
-- Start from the beginning: create a new pond and stock it normally.
select public.create_pond_with_initial_costs(jsonb_build_object('id','fafa3000-0000-0000-0000-000000000010',
 'farm_id',:'new_farm','name','Pond A','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_store_pl_record(gen_random_uuid(),:'new_farm',current_date,false,1000,0,0.1,100,0);
select public.start_pond_cycle('fafa3000-0000-0000-0000-000000000010',gen_random_uuid(),100,current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',null,true);
select public.reset_farm_data(gen_random_uuid(),:'new_farm','Reset farm') second_farm \gset
select pg_temp.check_reset((public.preview_farm_reset(:'second_farm')->>'ponds')::int=0,'Second reset also starts empty');
select pg_temp.check_reset(public.reset_farm_data('fafa5000-0000-0000-0000-000000000001','fafa2000-0000-0000-0000-000000000001','Reset farm')=:'second_farm'::uuid,'Old retry follows current farm without creating duplicates');
reset role;
select pg_temp.check_reset((select count(*)=1 from public.farms where owner_user_id='fafa1000-0000-0000-0000-000000000001' and name='Reset farm'),'Exactly one farm survives repeated resets');
select pg_temp.check_reset(not exists(select 1 from public.ponds where farm_id='fafa2000-0000-0000-0000-000000000001'),'Original history is physically deleted');
select pg_temp.check_reset(not exists(select 1 from public.farms where id=:'new_farm'),'Previous replacement is deleted');
select pg_temp.check_reset(not exists(select 1 from public.farm_members where farm_id=:'second_farm'),'Team access starts empty');
select pg_temp.check_reset(not exists(select 1 from public.farm_invitations where farm_id='fafa2000-0000-0000-0000-000000000001'),'Old invitation code is deleted');
select pg_temp.check_reset(exists(select 1 from public.farms where id='fafa2000-0000-0000-0000-000000000002'),'Other farm survives');
select pg_temp.check_reset((select count(*)=3 from public.profiles where id::text like 'fafa1000%'),'Account logins survive');
select pg_temp.check_reset(not exists(select 1 from public.farm_reset_deletion_scope),'Deletion privilege scope is removed');
select pg_temp.check_reset(not has_function_privilege('authenticated','public.farm_reset_deleting(jsonb)','EXECUTE'),'Deletion helper is private');
rollback;
