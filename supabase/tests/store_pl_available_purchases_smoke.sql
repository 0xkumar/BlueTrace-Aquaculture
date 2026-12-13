\set ON_ERROR_STOP on
-- Isolated transaction: the quantity projection never writes live data.
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_pl_available(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.check_pl_available_total(label text) returns void language plpgsql as $$
declare a jsonb;b jsonb;
begin
  a:=public.get_store_pl_available_purchases('b7220000-0000-0000-0000-000000000001');
  b:=public.get_store_pl_balance('b7220000-0000-0000-0000-000000000001');
  perform pg_temp.check_pl_available(
    (select coalesce(sum((r->>'remaining_purchased_pl')::bigint),0)=(b->>'purchased_pl')::bigint
      and coalesce(sum((r->>'remaining_bonus_pl')::bigint),0)=(b->>'bonus_pl')::bigint
      and coalesce(sum((r->>'remaining_quantity')::bigint),0)=(b->>'total_pl')::bigint
      from jsonb_array_elements(a) r),label);
end $$;
create function pg_temp.check_pl_lot(p_id uuid,purchased bigint,bonus bigint,label text) returns void language plpgsql as $$
declare a jsonb;
begin
  select r into a from jsonb_array_elements(public.get_store_pl_available_purchases(
    'b7220000-0000-0000-0000-000000000001')) r where r->>'id'=p_id::text;
  perform pg_temp.check_pl_available(a is not null and (a->>'remaining_purchased_pl')::bigint=purchased
    and (a->>'remaining_bonus_pl')::bigint=bonus and (a->>'remaining_quantity')::bigint=purchased+bonus,label);
  perform pg_temp.check_pl_available_total(label||' reconciles');
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('b7210000-0000-0000-0000-000000000001','+919700007201','{"full_name":"PL availability owner"}'),
 ('b7210000-0000-0000-0000-000000000002','+919700007202','{"full_name":"PL availability manager"}'),
 ('b7210000-0000-0000-0000-000000000003','+919700007203','{"full_name":"PL availability worker"}'),
 ('b7210000-0000-0000-0000-000000000004','+919700007204','{"full_name":"PL availability stranger"}'),
 ('b7210000-0000-0000-0000-000000000005','+919700007205','{"full_name":"PL availability technician"}');
update public.profiles set user_type='TECHNICIAN' where id='b7210000-0000-0000-0000-000000000005';
insert into public.farms(id,name,owner_user_id,timezone) values
 ('b7220000-0000-0000-0000-000000000001','PL availability farm','b7210000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('b7220000-0000-0000-0000-000000000002','Other PL availability farm','b7210000-0000-0000-0000-000000000004','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('b7220000-0000-0000-0000-000000000001','b7210000-0000-0000-0000-000000000002','MANAGER','WRITE'),
 ('b7220000-0000-0000-0000-000000000001','b7210000-0000-0000-0000-000000000003','WORKER','READ'),
 ('b7220000-0000-0000-0000-000000000001','b7210000-0000-0000-0000-000000000005','MANAGER','WRITE');
select pg_temp.check_pl_available(has_function_privilege('authenticated','public.get_store_pl_available_purchases(uuid)','EXECUTE')
  and not has_function_privilege('anon','public.get_store_pl_available_purchases(uuid)','EXECUTE'),
  'Only authenticated callers can read available PL purchases');
select set_config('request.jwt.claim.sub','b7210000-0000-0000-0000-000000000004',true);
set local role authenticated;
select public.save_store_pl_record('b7250000-0000-0000-0000-000000000099',
 'b7220000-0000-0000-0000-000000000002',current_date,false,999,99,1,999,0);
select set_config('request.jwt.claim.sub','b7210000-0000-0000-0000-000000000001',true);
select pg_temp.check_pl_available(public.get_store_pl_available_purchases(
 'b7220000-0000-0000-0000-000000000001')='[]'::jsonb,'Empty farm ignores other farms');
select public.save_store_pl_record('b7250000-0000-0000-0000-000000000001',
 'b7220000-0000-0000-0000-000000000001',current_date,false,100,20,1,100,0);
-- A later-entered, backdated receipt must remain later in allocation order.
select public.save_store_pl_record('b7250000-0000-0000-0000-000000000002',
 'b7220000-0000-0000-0000-000000000001',current_date-10,false,100,20,1,200,0);
do $$ declare n integer; begin
 for n in 1..2 loop
  perform public.create_pond_with_initial_costs(jsonb_build_object(
   'id','b7230000-0000-0000-0000-'||lpad(n::text,12,'0'),
   'farm_id','b7220000-0000-0000-0000-000000000001','name','PL availability pond '||n,
   'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
 end loop;
end $$;
select public.start_pond_cycle('b7230000-0000-0000-0000-000000000001',
 'b7240000-0000-0000-0000-000000000001',180,current_date,date_trunc('month',current_date)::date,
 2,'Availability hatchery','VANNAMEI',null,true);
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000002',50,10,'Stocking consumes original purchases including bonus');
select pg_temp.check_pl_available(jsonb_array_length(public.get_store_pl_available_purchases(
 'b7220000-0000-0000-0000-000000000001'))=1,'Fully depleted first receipt is hidden');
select public.save_store_pl_record('b7250000-0000-0000-0000-000000000003',
 'b7220000-0000-0000-0000-000000000001',current_date,false,100,10,1,100,0);
select public.edit_running_pond_cycle('b7230000-0000-0000-0000-000000000001',
 'b7240000-0000-0000-0000-000000000001','b7260000-0000-0000-0000-000000000001',120,
 current_date,date_trunc('month',current_date)::date,2,'Availability hatchery','VANNAMEI',null);
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000001',50,10,'Return restores original receipt ahead of newer purchases');
select public.edit_running_pond_cycle('b7230000-0000-0000-0000-000000000001',
 'b7240000-0000-0000-0000-000000000001','b7260000-0000-0000-0000-000000000002',60,
 current_date,date_trunc('month',current_date)::date,2,'Availability hatchery','VANNAMEI',null);
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000001',100,20,'Repeated returns preserve receipt identity');
select public.start_pond_cycle('b7230000-0000-0000-0000-000000000002',
 'b7240000-0000-0000-0000-000000000002',60,current_date,date_trunc('month',current_date)::date,
 2,'Availability hatchery','VANNAMEI',null,true);
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000001',48,12,'Another pond can consume returned portions');
select public.edit_running_pond_cycle('b7230000-0000-0000-0000-000000000001',
 'b7240000-0000-0000-0000-000000000001','b7260000-0000-0000-0000-000000000003',30,
 current_date,date_trunc('month',current_date)::date,2,'Availability hatchery','VANNAMEI',null);
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000002',75,15,'Later return restores its own original supplying receipt');
select public.edit_running_pond_cycle('b7230000-0000-0000-0000-000000000002',
 'b7240000-0000-0000-0000-000000000002','b7260000-0000-0000-0000-000000000004',90,
 current_date,date_trunc('month',current_date)::date,2,'Availability hatchery','VANNAMEI',null);
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000001',22,8,'Cycle increases reconsume available quantities only');
select public.edit_store_pl_record('b7260000-0000-0000-0000-000000000005',
 'b7220000-0000-0000-0000-000000000001','b7250000-0000-0000-0000-000000000001',
 current_date-1,110,30,1,null,null,0);
select pg_temp.check_pl_available_total('Corrected original quantities reconcile after replay');
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000001',32,13,'Original purchase correction replays component allocations');
-- A legacy manual removal can exhaust purchased PL while bonus stays available.
select public.save_store_pl_record('b7250000-0000-0000-0000-000000000004',
 'b7220000-0000-0000-0000-000000000001',current_date,true,32,0,0,0,0);
select pg_temp.check_pl_lot('b7250000-0000-0000-0000-000000000001',0,13,'Bonus-only remainder remains visible');
select pg_temp.check_pl_available((select count(*)=3 from jsonb_array_elements(public.get_store_edit_history(
 'b7220000-0000-0000-0000-000000000001',0,200)) r
 where r->>'kind'='pl_purchase' and r->>'crop_linked'='false'),'Purchase history still contains every original purchase');

-- Repeated reads do not mutate costs or stock. All members receive quantities
-- only, independent of the owner-only price history endpoint.
do $$ declare before_value jsonb;after_value jsonb;a jsonb;
begin
 before_value:=public.get_store_pl_balance('b7220000-0000-0000-0000-000000000001');
 a:=public.get_store_pl_available_purchases('b7220000-0000-0000-0000-000000000001');
 after_value:=public.get_store_pl_balance('b7220000-0000-0000-0000-000000000001');
 perform pg_temp.check_pl_available(before_value=after_value,'Projection preserves weighted carrying value');
 perform pg_temp.check_pl_available(not exists(select 1 from jsonb_array_elements(a) r
   where r ? 'total_cost' or r ? 'each_price' or r ? 'landed_unit_cost'),'Projection exposes no prices');
end $$;
select set_config('request.jwt.claim.sub','b7210000-0000-0000-0000-000000000002',true);
select pg_temp.check_pl_available_total('Manager available quantities reconcile');
select set_config('request.jwt.claim.sub','b7210000-0000-0000-0000-000000000003',true);
select pg_temp.check_pl_available_total('Worker available quantities reconcile');
select set_config('request.jwt.claim.sub','b7210000-0000-0000-0000-000000000004',true);
do $$ begin
 begin
  perform public.get_store_pl_available_purchases('b7220000-0000-0000-0000-000000000001');
  raise exception 'FAILED: another farm exposed';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','b7210000-0000-0000-0000-000000000005',true);
do $$ begin
 begin
  perform public.get_store_pl_available_purchases('b7220000-0000-0000-0000-000000000001');
  raise exception 'FAILED: technician farm exposed';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','b7210000-0000-0000-0000-000000000001',true);
do $$ declare b jsonb;
begin
 b:=public.get_store_pl_balance('b7220000-0000-0000-0000-000000000001');
 perform public.remove_store_pl_record('b7250000-0000-0000-0000-000000000005',
  'b7220000-0000-0000-0000-000000000001',current_date,(b->>'total_pl')::bigint,0,0);
 perform pg_temp.check_pl_available(public.get_store_pl_available_purchases(
  'b7220000-0000-0000-0000-000000000001')='[]'::jsonb,'Depleted warehouse has no available purchases');
 perform pg_temp.check_pl_available_total('Drained stock reconciles');
end $$;
rollback;
