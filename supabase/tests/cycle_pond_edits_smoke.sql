\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_edit(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ec100000-0000-0000-0000-000000000001','+919700009001','{"full_name":"Cycle edit owner"}'),
 ('ec100000-0000-0000-0000-000000000002','+919700009002','{"full_name":"Cycle edit stranger"}'),
 ('ec100000-0000-0000-0000-000000000003','+919700009003','{"full_name":"Cycle edit manager"}');
insert into public.farms(id,name,owner_user_id) values
 ('ec200000-0000-0000-0000-000000000001','Cycle edit farm','ec100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('ec200000-0000-0000-0000-000000000001','ec100000-0000-0000-0000-000000000003','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','ec100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare n integer; begin
 for n in 1..4 loop
  perform public.create_pond_with_initial_costs(jsonb_build_object(
   'id','ec300000-0000-0000-0000-'||lpad(n::text,12,'0'),
   'farm_id','ec200000-0000-0000-0000-000000000001','name','Editable pond '||n,
   'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
 end loop;
end $$;
select public.save_store_pl_record('ec500000-0000-0000-0000-000000000001',
 'ec200000-0000-0000-0000-000000000001',current_date,false,110000,0,0.01,1100,0);
select public.start_pond_cycle('ec300000-0000-0000-0000-000000000001',
 'ec400000-0000-0000-0000-000000000001',100000,current_date-30,date_trunc('month',current_date)::date,
 4,'First hatchery','VANNAMEI',0,true);
select public.start_pond_cycle('ec300000-0000-0000-0000-000000000002',
 'ec400000-0000-0000-0000-000000000002',10000,current_date-10,date_trunc('month',current_date)::date,
 2,'Second hatchery','VANNAMEI',0,true);
-- Existing first-stocking retries remain valid. A fresh legacy API request
-- must not append PL to a running Store cycle outside its valued edit path.
select pg_temp.check_edit(public.record_pond_stocking('ec300000-0000-0000-0000-000000000001',
 null,'First hatchery','VANNAMEI',100000,0,current_date-30,'ec400000-0000-0000-0000-000000000001')=
 (select id from public.pond_seed_stockings where crop_id='ec400000-0000-0000-0000-000000000001'),
 'Initial legacy stocking retry remains idempotent');
do $$ begin
 begin
  perform public.record_pond_stocking('ec300000-0000-0000-0000-000000000001',
   null,'Bypass attempt','VANNAMEI',20000,0,current_date,'ec900000-0000-0000-0000-000000000001');
  raise exception 'FAILED: legacy API appended unvalued PL';
 exception when raise_exception then
  if sqlerrm not like 'This pond is already stocked.%' then raise; end if;
 end;
end $$;
select public.save_feeding_tray_observation('ec300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id','ec600000-0000-0000-0000-000000000001','feeding_date',current_date-1,
 'feed_number',1,'check_after_minutes',60,'readings',jsonb_build_array('EMPTY','FEW','LOT','EMPTY')));
-- Exhausted Store cannot supply an extra 20,000 PL, even for an owner.
do $$ begin
 begin
  perform public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000001',
   'ec400000-0000-0000-0000-000000000001','ec700000-0000-0000-0000-000000000099',120000,
   current_date-30,date_trunc('month',current_date)::date,2,'First hatchery','VANNAMEI',0);
  raise exception 'FAILED: unavailable PL accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_edit((select total_stocked_pl=100000 and check_tray_count=4 from public.ponds
 where id='ec300000-0000-0000-0000-000000000001'),'Failed increase changes neither PL nor tray configuration');
-- A reduction returns real PL and carrying value, leaving original bill intact.
select public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000001',
 'ec400000-0000-0000-0000-000000000001','ec700000-0000-0000-0000-000000000001',80000,
 current_date-30,date_trunc('month',current_date)::date,2,'Corrected hatchery','VANNAMEI',0);
select public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000001',
 'ec400000-0000-0000-0000-000000000001','ec700000-0000-0000-0000-000000000001',80000,
 current_date-30,date_trunc('month',current_date)::date,2,'Corrected hatchery','VANNAMEI',0);
select pg_temp.check_edit((public.get_store_pl_balance('ec200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=20000,
 'Reducing 100000 to 80000 returns 20000 once, including retries');
select pg_temp.check_edit((select amount=1000 from public.manual_expenses where id='ec400000-0000-0000-0000-000000000001'),
 'Original Store bill is unchanged');
select pg_temp.check_edit((select amount=-200 from public.manual_expenses where id='ec700000-0000-0000-0000-000000000001'),
 'Reduction posts a separate protected cost refund');
select pg_temp.check_edit((select total_expenditure=800 from public.get_pond_cycle_financials('ec300000-0000-0000-0000-000000000001')),
 'Current economics includes the refund');
select pg_temp.check_edit((public.get_store_crop_report('ec400000-0000-0000-0000-000000000001')->'expenses'->>'PL')::numeric=800,
 'Store crop report includes the refund');
select pg_temp.check_edit((select readings=array['EMPTY','FEW','LOT','EMPTY']::text[] from public.pond_tray_checks
 where id='ec600000-0000-0000-0000-000000000001'),'Old four-tray observation remains unchanged');
-- New observations use two trays. Editing the old observation keeps four.
select public.save_feeding_tray_observation('ec300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id','ec600000-0000-0000-0000-000000000002','feeding_date',current_date,
 'feed_number',1,'check_after_minutes',60,'readings',jsonb_build_array('EMPTY','FEW')));
select public.save_feeding_tray_observation('ec300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id','ec600000-0000-0000-0000-000000000001','feeding_date',current_date-1,
 'feed_number',1,'check_after_minutes',75,'readings',jsonb_build_array('FEW','FEW','LOT','EMPTY'),
 'expected_revision',(select updated_at from public.pond_tray_checks where id='ec600000-0000-0000-0000-000000000001')));
do $$ begin
 begin
  perform public.save_feeding_tray_observation('ec300000-0000-0000-0000-000000000001',jsonb_build_object(
   'id','ec600000-0000-0000-0000-000000000003','feeding_date',current_date,'feed_number',2,
   'check_after_minutes',60,'readings',jsonb_build_array('EMPTY','FEW','LOT','EMPTY')));
  raise exception 'FAILED: future observation accepted old tray count';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000001',
   'ec400000-0000-0000-0000-000000000001','ec700000-0000-0000-0000-000000000098',80000,
   current_date,date_trunc('month',current_date)::date,2,'Corrected hatchery','VANNAMEI',0);
  raise exception 'FAILED: stocking moved after observations';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000001',
   'ec400000-0000-0000-0000-000000000001','ec700000-0000-0000-0000-000000000001',80001,
   current_date-30,date_trunc('month',current_date)::date,2,'Corrected hatchery','VANNAMEI',0);
  raise exception 'FAILED: changed retry accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.correct_pond_stocking((select id from public.pond_seed_stockings
    where crop_id='ec400000-0000-0000-0000-000000000001'),90000,0,current_date-30);
  raise exception 'FAILED: old correction bypasses Store accounting';
 exception when sqlstate '22023' then null; end;
end $$;
-- The returned 20,000 can be assigned to another already running cycle.
select public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000002',
 'ec400000-0000-0000-0000-000000000002','ec700000-0000-0000-0000-000000000002',30000,
 current_date-10,date_trunc('month',current_date)::date,2,'Second hatchery','VANNAMEI',0);
select pg_temp.check_edit((public.get_store_pl_balance('ec200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=0,
 'Second running cycle consumes the returned stock');
select pg_temp.check_edit((select total_expenditure=300 from public.get_pond_cycle_financials('ec300000-0000-0000-0000-000000000002')),
 'Second crop inherits exactly the returned PL cost');
select public.edit_pond_details('ec300000-0000-0000-0000-000000000001','Updated pond',2,'hectare',2,'meters');
select pg_temp.check_edit((select area_square_meters=20000 and depth_meters=2 and
 total_stocked_pl/area_square_meters=4 and name='Updated pond' from public.ponds
 where id='ec300000-0000-0000-0000-000000000001'),'Edited dimensions supply new stocking density and volume');
reset role;
select pg_temp.check_edit((select sum(cost_delta)=0 and sum(quantity_delta)=0 from public.store_pl_cost_movements
 where farm_id='ec200000-0000-0000-0000-000000000001'),'Store quantity and money both conserved');
select pg_temp.check_edit(not has_column_privilege('authenticated','public.ponds','purchased_pl','UPDATE') and
 not has_column_privilege('authenticated','public.ponds','bonus_pl','UPDATE') and
 not has_table_privilege('authenticated','public.pond_crop_cycles','UPDATE') and
 not has_table_privilege('authenticated','public.pond_seed_stockings','UPDATE'),
 'Direct client writes cannot bypass cycle accounting');
-- A later-cycle date correction keeps the original dated bill attributed to
-- this crop, consistently across financials, Store reporting and shifting.
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date,closed_at) values
 ('ec400000-0000-0000-0000-000000000099','ec300000-0000-0000-0000-000000000002',
 'VANNAMEI',current_date-30,now()-interval '20 days');
set local role authenticated;
select public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000002',
 'ec400000-0000-0000-0000-000000000002','ec700000-0000-0000-0000-000000000006',30000,
 current_date-9,date_trunc('month',current_date)::date,2,'Second hatchery','VANNAMEI',0);
select pg_temp.check_edit((select total_expenditure=300 from public.get_pond_cycle_financials('ec300000-0000-0000-0000-000000000002')) and
 (public.get_store_crop_report('ec400000-0000-0000-0000-000000000002')->'expenses'->>'PL')::numeric=300 and
 (public.preview_nursery_shift('ec300000-0000-0000-0000-000000000002',
 'ec300000-0000-0000-0000-000000000004',15000,current_date)->>'inherited_pl_cost_rupees')::numeric=150,
 'Date correction preserves explicitly linked crop bills across all cost calculations');
select public.shift_nursery_crop_with_measurements('ec800000-0000-0000-0000-000000000001',
 'ec300000-0000-0000-0000-000000000002','ec300000-0000-0000-0000-000000000004',5000,current_date,12.5,2.5,'g');
select pg_temp.check_edit(not (public.get_pond_edit_context('ec300000-0000-0000-0000-000000000002')->>'can_edit_stocking')::boolean,
 'Nursery source reports locked PL provenance');
do $$ begin
 begin
  perform public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000002',
   'ec400000-0000-0000-0000-000000000002','ec700000-0000-0000-0000-000000000007',29000,
   current_date-9,date_trunc('month',current_date)::date,2,'Second hatchery','VANNAMEI',0);
  raise exception 'FAILED: edited stock underlying an existing nursery transfer';
 exception when sqlstate '22023' then null; end;
end $$;
-- Every edit, including its private read context, is owner-only.
set local role authenticated;
do $$ declare actor text; begin
 foreach actor in array array['ec100000-0000-0000-0000-000000000002','ec100000-0000-0000-0000-000000000003'] loop
  perform set_config('request.jwt.claim.sub',actor,true);
  begin
   perform public.get_pond_edit_context('ec300000-0000-0000-0000-000000000001');
   raise exception 'FAILED: non-owner read private edit context';
  exception when insufficient_privilege then null; end;
  begin
   perform public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000001',
    'ec400000-0000-0000-0000-000000000001','ec700000-0000-0000-0000-000000000010',80000,
    current_date-30,date_trunc('month',current_date)::date,2,'First hatchery','VANNAMEI',0);
   raise exception 'FAILED: non-owner edited cycle';
  exception when insufficient_privilege then null; end;
  begin
   perform public.edit_pond_details('ec300000-0000-0000-0000-000000000001','Intruder',1,'acre',5,'feet');
   raise exception 'FAILED: non-owner edited pond';
  exception when insufficient_privilege then null; end;
 end loop;
end $$;
select set_config('request.jwt.claim.sub','ec100000-0000-0000-0000-000000000001',true);
-- An all-bonus return is valid and stays distinct from a purchased addition.
select public.save_store_pl_record('ec500000-0000-0000-0000-000000000002',
 'ec200000-0000-0000-0000-000000000001',current_date,false,1,100,1,1,0);
select public.start_pond_cycle('ec300000-0000-0000-0000-000000000003',
 'ec400000-0000-0000-0000-000000000003',100,current_date,date_trunc('month',current_date)::date,
 1,'Bonus hatchery','VANNAMEI',null,true);
select public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000003',
 'ec400000-0000-0000-0000-000000000003','ec700000-0000-0000-0000-000000000003',99,
 current_date,date_trunc('month',current_date)::date,1,'Bonus hatchery','VANNAMEI',null);
select public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000003',
 'ec400000-0000-0000-0000-000000000003','ec700000-0000-0000-0000-000000000004',98,
 current_date,date_trunc('month',current_date)::date,1,'Bonus hatchery','VANNAMEI',null);
select pg_temp.check_edit((select not removing and purchased_pl=0 and bonus_pl=1 from public.store_pl_records
 where id='ec700000-0000-0000-0000-000000000004'),'Returning all-bonus remainder succeeds');
-- Expense failure must restore stock, its value and configuration atomically.
reset role;
create function pg_temp.reject_edit_expense() returns trigger language plpgsql as $$
begin if new.cycle_edit_request_id='ec700000-0000-0000-0000-000000000005' then
 raise exception 'Injected edit expense failure' using errcode='22023'; end if; return new; end $$;
create trigger reject_edit_expense before insert on public.manual_expenses for each row execute function pg_temp.reject_edit_expense();
set local role authenticated;
do $$ begin
 begin
  perform public.edit_running_pond_cycle('ec300000-0000-0000-0000-000000000003',
   'ec400000-0000-0000-0000-000000000003','ec700000-0000-0000-0000-000000000005',97,
   current_date,date_trunc('month',current_date)::date,3,'Failing hatchery','VANNAMEI',null);
  raise exception 'FAILED: injected expense failure did not fire';
 exception when sqlstate '22023' then null; end;
end $$;
reset role;
select pg_temp.check_edit((select total_stocked_pl=98 and check_tray_count=1 from public.ponds
 where id='ec300000-0000-0000-0000-000000000003') and
 not exists(select 1 from public.pond_cycle_edit_requests where id='ec700000-0000-0000-0000-000000000005') and
 not exists(select 1 from public.store_pl_cost_movements where store_pl_record_id='ec700000-0000-0000-0000-000000000005'),
 'Expense failure rolls back request, stock movement, cost and configuration');
drop trigger reject_edit_expense on public.manual_expenses;
rollback;
