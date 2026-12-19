\set ON_ERROR_STOP on
create schema permission_repair_test;
create function permission_repair_test.assert(ok boolean, label text)
returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'FAILED: %', label; end if;
end $$;

insert into auth.users(id, phone, phone_confirmed_at, raw_user_meta_data) values
 ('bf100000-0000-0000-0000-000000000001', '+919601000001', now(), '{"full_name":"Repair owner"}'),
 ('bf100000-0000-0000-0000-000000000002', '+919601000002', now(), '{"full_name":"Repair member"}'),
 ('bf100000-0000-0000-0000-000000000003', '+919601000003', now(), '{"full_name":"Legacy member"}');
insert into public.farms(id, owner_user_id, name) values
 ('bf200000-0000-0000-0000-000000000001', 'bf100000-0000-0000-0000-000000000001', 'Repair Farm A'),
 ('bf200000-0000-0000-0000-000000000002', 'bf100000-0000-0000-0000-000000000001', 'Repair Farm B');
insert into public.farm_members(id, farm_id, user_id, role, default_permission_level) values
 ('bf300000-0000-0000-0000-000000000001', 'bf200000-0000-0000-0000-000000000001', 'bf100000-0000-0000-0000-000000000002', 'WORKER', 'READ'),
 ('bf300000-0000-0000-0000-000000000002', 'bf200000-0000-0000-0000-000000000002', 'bf100000-0000-0000-0000-000000000002', 'MANAGER', 'WRITE'),
 ('bf300000-0000-0000-0000-000000000003', 'bf200000-0000-0000-0000-000000000001', 'bf100000-0000-0000-0000-000000000003', 'WORKER', 'WRITE');
insert into public.farm_invitations(farm_id, mobile, role, permission_level, status, invited_by, claimed_by, claimed_at, created_at) values
 ('bf200000-0000-0000-0000-000000000001', '+919601000002', 'WORKER', 'WRITE', 'CLAIMED', 'bf100000-0000-0000-0000-000000000001', 'bf100000-0000-0000-0000-000000000002', now()-interval '2 days', now()-interval '3 days'),
 ('bf200000-0000-0000-0000-000000000001', '+919601000002', 'WORKER', 'READ', 'CLAIMED', 'bf100000-0000-0000-0000-000000000001', 'bf100000-0000-0000-0000-000000000002', now()-interval '1 day', now()-interval '2 days'),
 ('bf200000-0000-0000-0000-000000000002', '+919601000002', 'MANAGER', 'WRITE', 'CLAIMED', 'bf100000-0000-0000-0000-000000000001', 'bf100000-0000-0000-0000-000000000002', now(), now());

select set_config('request.jwt.claim.sub', 'bf100000-0000-0000-0000-000000000001', false);
set role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','bf400000-0000-0000-0000-000000000001','farm_id','bf200000-0000-0000-0000-000000000001',
 'name','Assigned pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','bf400000-0000-0000-0000-000000000002','farm_id','bf200000-0000-0000-0000-000000000001',
 'name','Other pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
reset role;
insert into public.farm_member_pond_access(farm_member_id, pond_id, permission_level) values
 ('bf300000-0000-0000-0000-000000000001','bf400000-0000-0000-0000-000000000001','READ');

create table permission_repair_test.members_before as
 select id, to_jsonb(m)-'default_permission_level'-'updated_at' as data from public.farm_members m;
create table permission_repair_test.access_before as select * from public.farm_member_pond_access;
create table permission_repair_test.functions_before as
 select p.oid, pg_get_functiondef(p.oid) as definition
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prokind='f';
create table permission_repair_test.policies_before as select * from pg_policies where schemaname='public';

-- Reproduce the confirmed live schema defect while keeping current functions.
alter table public.farm_members drop column default_permission_level;
