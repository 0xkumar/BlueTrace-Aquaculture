\set ON_ERROR_STOP on
-- Isolated transaction: these users, purchases and ponds never persist.
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_pl_balance(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.check_owner_pl_balance(purchased bigint,bonus bigint,cost numeric,label text)
returns void language plpgsql as $$
declare b jsonb;
begin
  b:=public.get_store_pl_balance('b7120000-0000-0000-0000-000000000001');
  perform pg_temp.check_pl_balance((b->>'purchased_pl')::bigint=purchased
    and (b->>'bonus_pl')::bigint=bonus and (b->>'total_pl')::bigint=purchased+bonus
    and (b->>'remaining_cost')::numeric=cost and jsonb_typeof(b->'remaining_cost')='string',label);
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('b7110000-0000-0000-0000-000000000001','+919700007101','{"full_name":"PL value owner"}'),
 ('b7110000-0000-0000-0000-000000000002','+919700007102','{"full_name":"PL value manager"}'),
 ('b7110000-0000-0000-0000-000000000003','+919700007103','{"full_name":"PL value worker"}'),
 ('b7110000-0000-0000-0000-000000000004','+919700007104','{"full_name":"Other PL owner"}'),
 ('b7110000-0000-0000-0000-000000000005','+919700007105','{"full_name":"PL technician"}');
update public.profiles set user_type='TECHNICIAN' where id='b7110000-0000-0000-0000-000000000005';
insert into public.farms(id,name,owner_user_id,timezone) values
 ('b7120000-0000-0000-0000-000000000001','PL value farm','b7110000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('b7120000-0000-0000-0000-000000000002','Other PL value farm','b7110000-0000-0000-0000-000000000004','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('b7120000-0000-0000-0000-000000000001','b7110000-0000-0000-0000-000000000002','MANAGER','WRITE'),
 ('b7120000-0000-0000-0000-000000000001','b7110000-0000-0000-0000-000000000003','WORKER','READ'),
 ('b7120000-0000-0000-0000-000000000001','b7110000-0000-0000-0000-000000000005','MANAGER','WRITE');

select pg_temp.check_pl_balance(has_function_privilege('authenticated','public.get_store_pl_balance(uuid)','EXECUTE')
  and not has_function_privilege('anon','public.get_store_pl_balance(uuid)','EXECUTE'),
  'Only authenticated callers may execute the PL balance API');

select set_config('request.jwt.claim.sub','b7110000-0000-0000-0000-000000000004',true);
set local role authenticated;
select public.save_store_pl_record('b7150000-0000-0000-0000-000000000099',
 'b7120000-0000-0000-0000-000000000002',current_date,false,33,0,1,123,4);
select set_config('request.jwt.claim.sub','b7110000-0000-0000-0000-000000000001',true);
select pg_temp.check_owner_pl_balance(0,0,0,'Empty farm has a known zero cost and ignores other farms');

select public.save_store_pl_record('b7150000-0000-0000-0000-000000000001',
 'b7120000-0000-0000-0000-000000000001',current_date,false,200000,50000,0.35,70000,25000);
select public.save_store_pl_record('b7150000-0000-0000-0000-000000000001',
 'b7120000-0000-0000-0000-000000000001',current_date,false,200000,50000,0.35,70000,25000);
select pg_temp.check_owner_pl_balance(200000,50000,95000,'Invoice and transport are valued once across purchased and bonus PL');

select public.edit_store_pl_record('b7160000-0000-0000-0000-000000000001',
 'b7120000-0000-0000-0000-000000000001','b7150000-0000-0000-0000-000000000001',
 current_date,200000,50000,0.35,75000,25000,0);
select pg_temp.check_owner_pl_balance(200000,50000,100000,'Purchase corrections immediately update the live balance value');

select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','b7130000-0000-0000-0000-000000000001','farm_id','b7120000-0000-0000-0000-000000000001',
 'name','PL value pond one','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.start_pond_cycle('b7130000-0000-0000-0000-000000000001',
 'b7140000-0000-0000-0000-000000000001',100000,current_date,date_trunc('month',current_date)::date,
 2,'PL balance hatchery','VANNAMEI',null,true);
select pg_temp.check_owner_pl_balance(120000,30000,60000,'Pond stocking subtracts its carrying cost from the warehouse');

select public.edit_store_pl_record('b7160000-0000-0000-0000-000000000002',
 'b7120000-0000-0000-0000-000000000001','b7150000-0000-0000-0000-000000000001',
 current_date,200000,50000,0.35,100000,25000,1);
select pg_temp.check_owner_pl_balance(120000,30000,75000,'Price corrections reprice the remaining warehouse stock after pond use');
select pg_temp.check_pl_balance((select amount=50000 from public.manual_expenses
 where store_pl_record_id='b7140000-0000-0000-0000-000000000001'),
 'Repriced pond and warehouse costs account for the corrected bill exactly');

-- Legacy removals remain in the ledger, even though their creation UI has
-- been removed. Their quoted prices must never replace carrying value.
select public.remove_store_pl_record('b7150000-0000-0000-0000-000000000002',
 'b7120000-0000-0000-0000-000000000001',current_date,50000,9,450000);
select pg_temp.check_owner_pl_balance(80000,20000,50000,'Legacy removal consumes carrying cost rather than the entered quote');

select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','b7130000-0000-0000-0000-000000000002','farm_id','b7120000-0000-0000-0000-000000000001',
 'name','PL value pond two','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.start_pond_cycle('b7130000-0000-0000-0000-000000000002',
 'b7140000-0000-0000-0000-000000000002',100000,current_date,date_trunc('month',current_date)::date,
 2,'PL balance hatchery','VANNAMEI',null,true);
select pg_temp.check_owner_pl_balance(0,0,0,'Draining the warehouse takes its exact remaining value');
select public.save_store_pl_record('b7150000-0000-0000-0000-000000000003',
 'b7120000-0000-0000-0000-000000000001',current_date,false,10,0,0,0,0);
select pg_temp.check_owner_pl_balance(10,0,0,'An explicitly free purchase has a known zero value with nonzero stock');

select set_config('request.jwt.claim.sub','b7110000-0000-0000-0000-000000000002',true);
select pg_temp.check_pl_balance(public.get_store_pl_balance('b7120000-0000-0000-0000-000000000001')=
 '{"purchased_pl":10,"bonus_pl":0,"total_pl":10,"remaining_cost":null}'::jsonb,
 'Manager sees quantities without learning the owner-only value');
select set_config('request.jwt.claim.sub','b7110000-0000-0000-0000-000000000003',true);
select pg_temp.check_pl_balance(public.get_store_pl_balance('b7120000-0000-0000-0000-000000000001')=
 '{"purchased_pl":10,"bonus_pl":0,"total_pl":10,"remaining_cost":null}'::jsonb,
 'Worker sees quantities without learning the owner-only value');
do $$ begin
  begin
    perform * from public.store_pl_cost_movements;
    raise exception 'FAILED: private PL valuation table readable';
  exception when insufficient_privilege then null; end;
end $$;

select set_config('request.jwt.claim.sub','b7110000-0000-0000-0000-000000000004',true);
do $$ begin
  begin
    perform public.get_store_pl_balance('b7120000-0000-0000-0000-000000000001');
    raise exception 'FAILED: foreign farm balance exposed';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','b7110000-0000-0000-0000-000000000005',true);
do $$ begin
  begin
    perform public.get_store_pl_balance('b7120000-0000-0000-0000-000000000001');
    raise exception 'FAILED: technician balance exposed';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
