\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_pl_cost(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
-- Historical bills, including old manual total overrides, are not rewritten.
select pg_temp.check_pl_cost((select sum(cost_delta)=100000 and sum(quantity_delta)=250000
 from public.store_pl_cost_movements where farm_id='ae200000-0000-0000-0000-000000000001'),
 'Historical 75000 bill plus 25000 transportation values all 250000 PL');
select pg_temp.check_pl_cost((select cost_delta=-0.50 from public.store_pl_cost_movements
 where store_pl_record_id='ae500000-0000-0000-0000-000000000003'),
 'Historical removal carrying value ignores its entered price and transportation');
select pg_temp.check_pl_cost((select total_pl_price=75000 and each_pl_price_rupees=0.35
 from public.store_pl_records where id='ae500000-0000-0000-0000-000000000001'),'Historical entered bill preserved');
select set_config('request.jwt.claim.sub','ae100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','ae300000-0000-0000-0000-000000000009','farm_id','ae200000-0000-0000-0000-000000000001',
 'name','Historical landed cost pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.start_pond_cycle('ae300000-0000-0000-0000-000000000009',
 'ae400000-0000-0000-0000-000000000009',100000,current_date,date_trunc('month',current_date)::date,
 1,'Historical cost hatchery','VANNAMEI',null,true);
select pg_temp.check_pl_cost((select amount=40000 from public.manual_expenses
 where store_pl_record_id='ae400000-0000-0000-0000-000000000009'),
 'Historical overridden 75000 plus 25000 bill allocates 40000 to 100000 PL');
reset role;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('af100000-0000-0000-0000-000000000001','+919700000321','{"full_name":"PL cost owner"}'),
 ('af100000-0000-0000-0000-000000000002','+919700000322','{"full_name":"PL other owner"}'),
 ('af100000-0000-0000-0000-000000000003','+919700000323','{"full_name":"PL cost manager"}');
insert into public.farms(id,name,owner_user_id) values
 ('af200000-0000-0000-0000-000000000001','PL cost farm','af100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('af200000-0000-0000-0000-000000000001','af100000-0000-0000-0000-000000000003','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare n integer; begin
 for n in 1..5 loop
  perform public.create_pond_with_initial_costs(jsonb_build_object(
   'id','af300000-0000-0000-0000-'||lpad(n::text,12,'0'),
   'farm_id','af200000-0000-0000-0000-000000000001','name','PL Cost Pond '||n,
   'species','VANNAMEI','boundary_geojson',
   '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
 end loop;
end $$;
-- New automatic bill: 200000 x .35 = 70000; transport 25000 means
-- 95000 / 250000 = .38 per PL, including bonus PL.
select public.save_store_pl_record('af500000-0000-0000-0000-000000000001',
 'af200000-0000-0000-0000-000000000001',current_date,false,200000,50000,0.35,70000,25000);
select public.start_pond_cycle('af300000-0000-0000-0000-000000000001',
 'af400000-0000-0000-0000-000000000001',100000,current_date,date_trunc('month',current_date)::date,
 2,'Cost hatchery','VANNAMEI',null,true);
select public.start_pond_cycle('af300000-0000-0000-0000-000000000001',
 'af400000-0000-0000-0000-000000000001',100000,current_date,date_trunc('month',current_date)::date,
 2,'Cost hatchery','VANNAMEI',null,true);
select pg_temp.check_pl_cost((select count(*)=1 and sum(amount)=38000 and bool_and(category='PL purchase')
 and bool_and(crop_id='af400000-0000-0000-0000-000000000001')
 from public.manual_expenses where pond_id='af300000-0000-0000-0000-000000000001'),
 'Pond receives 38000 inclusive PL cost once, linked to crop');
select pg_temp.check_pl_cost((select total_expenditure=38000 and transportation_cost=0
 from public.get_pond_cycle_financials('af300000-0000-0000-0000-000000000001')),
 'Pond financials include PL transport once inside PL cost');
select pg_temp.check_pl_cost((public.get_store_crop_report('af400000-0000-0000-0000-000000000001')->'expenses'->>'PL')::numeric=38000,
 'Crop store report reads the same PL cost');
select pg_temp.check_pl_cost((public.preview_nursery_shift('af300000-0000-0000-0000-000000000001',
 'af300000-0000-0000-0000-000000000003',50000,current_date)->>'inherited_pl_cost_rupees')::numeric=19000
 and (public.preview_nursery_shift('af300000-0000-0000-0000-000000000001',
 'af300000-0000-0000-0000-000000000003',50000,current_date)->>'inherited_transport_cost_rupees')::numeric=0,
 'Nursery transfer keeps landed cost inside PL expense');
-- A past crop expense explicitly linked to that crop must not leak into this
-- crop even if its reporting date was entered late.
reset role;
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date,closed_at) values
 ('af400000-0000-0000-0000-000000000098','af300000-0000-0000-0000-000000000001',
 'VANNAMEI',current_date-10,now()-interval '1 day');
insert into public.manual_expenses(pond_id,crop_id,expense_date,category,amount,entered_by) values
 ('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000098',
 current_date,'PL purchase',123,'af100000-0000-0000-0000-000000000001');
set local role authenticated;
select pg_temp.check_pl_cost((select total_expenditure=38000
 from public.get_pond_cycle_financials('af300000-0000-0000-0000-000000000001')),
 'Pond financials exclude a date-overlapping explicitly different crop expense');
select pg_temp.check_pl_cost((public.get_store_crop_report('af400000-0000-0000-0000-000000000001')->'expenses'->>'PL')::numeric=38000,
 'Store crop report excludes other linked crop expenses');
select pg_temp.check_pl_cost((public.preview_nursery_shift('af300000-0000-0000-0000-000000000001',
 'af300000-0000-0000-0000-000000000003',50000,current_date)->>'inherited_pl_cost_rupees')::numeric=19000,
 'Nursery transfer excludes another crop expense');
-- Monetary movements are private even to operational Store readers.
do $$ begin
 begin
  perform * from public.store_pl_cost_movements;
  raise exception 'FAILED: private PL cost movements readable';
 exception when insufficient_privilege then null; end;
end $$;
-- One aggregate remove field splits Purchased/Bonus on the server. Its entered
-- price calculates a record total, not a new valuation of the remaining PL.
select public.remove_store_pl_record('af500000-0000-0000-0000-000000000002',
 'af200000-0000-0000-0000-000000000001',current_date,50000,0.8,40000);
select public.remove_store_pl_record('af500000-0000-0000-0000-000000000002',
 'af200000-0000-0000-0000-000000000001',current_date,50000,0.8,40000);
select pg_temp.check_pl_cost((public.get_store_pl_balance('af200000-0000-0000-0000-000000000001')-'remaining_cost')=
 '{"purchased_pl":80000,"bonus_pl":20000,"total_pl":100000}'::jsonb,'Aggregate removal and retry preserve whole PL mix');
do $$ begin
 begin
  perform public.remove_store_pl_record('af500000-0000-0000-0000-000000000002',
   'af200000-0000-0000-0000-000000000001',current_date,50001,0.8,40000.8);
  raise exception 'FAILED: changed removal request accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.remove_store_pl_record('af500000-0000-0000-0000-000000000003',
   'af200000-0000-0000-0000-000000000001',current_date,1,0.35,0.36);
  raise exception 'FAILED: non-calculated removal total accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.remove_store_pl_record('af400000-0000-0000-0000-000000000001',
   'af200000-0000-0000-0000-000000000001',current_date,100000,0,0);
  raise exception 'FAILED: cycle allocation reused as manual aggregate request';
 exception when sqlstate '22023' then null; end;
end $$;
reset role;
select pg_temp.check_pl_cost((select sum(cost_delta)=38000 and sum(quantity_delta)=100000
 from public.store_pl_cost_movements where farm_id='af200000-0000-0000-0000-000000000001'),
 'Remaining PL retains 38000 value, independent of 40000 removal quote');
select pg_temp.check_pl_cost((select cost_delta=-19000 from public.store_pl_cost_movements
 where store_pl_record_id='af500000-0000-0000-0000-000000000002'),'50000 removed PL carry their proportional 19000 cost');
-- Failure while posting expense must roll back crop, stock debit and cost.
create function pg_temp.reject_pl_expense() returns trigger language plpgsql as $$
begin if new.store_pl_record_id='af400000-0000-0000-0000-000000000099' then
 raise exception 'Test expense write failure' using errcode='22023'; end if; return new; end $$;
create trigger reject_pl_expense before insert on public.manual_expenses
 for each row execute function pg_temp.reject_pl_expense();
set local role authenticated;
do $$ begin
 begin
  perform public.start_pond_cycle('af300000-0000-0000-0000-000000000002',
   'af400000-0000-0000-0000-000000000099',50000,current_date,date_trunc('month',current_date)::date,
   1,'Failing hatchery','VANNAMEI',null,true);
  raise exception 'FAILED: injected expense failure did not fire';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_pl_cost((public.get_store_pl_balance('af200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=100000,
 'Expense failure restores quantity');
reset role;
select pg_temp.check_pl_cost((select count(*)=0 from public.store_pl_cost_movements
 where store_pl_record_id='af400000-0000-0000-0000-000000000099'),'Expense failure leaves no cost movement');
select pg_temp.check_pl_cost((select count(*)=0 from public.pond_crop_cycles
 where id='af400000-0000-0000-0000-000000000099'),'Expense failure leaves no crop');
drop trigger reject_pl_expense on public.manual_expenses;
-- Value cannot be modified separately from its immutable stock allocation.
do $$ begin
 begin
  update public.manual_expenses set amount=1 where store_pl_record_id='af400000-0000-0000-0000-000000000001';
  raise exception 'FAILED: source PL cost changed';
 exception when insufficient_privilege then null; end;
 begin
  delete from public.manual_expenses where store_pl_record_id='af400000-0000-0000-0000-000000000001';
  raise exception 'FAILED: source PL cost deleted';
 exception when insufficient_privilege then null; end;
end $$;
set local role authenticated;
select public.start_pond_cycle('af300000-0000-0000-0000-000000000002',
 'af400000-0000-0000-0000-000000000002',100000,current_date,date_trunc('month',current_date)::date,
 1,'Final hatchery','VANNAMEI',null,true);
reset role;
select pg_temp.check_pl_cost((select sum(cost_delta)=0 and sum(quantity_delta)=0 from public.store_pl_cost_movements
 where farm_id='af200000-0000-0000-0000-000000000001'),'Final stocking drains all remaining value');
set local role authenticated;
-- Weighted average for multiple purchase bills.
select public.save_store_pl_record('af500000-0000-0000-0000-000000000010',
 'af200000-0000-0000-0000-000000000001',current_date,false,2,0,0.5,1,0);
select public.save_store_pl_record('af500000-0000-0000-0000-000000000011',
 'af200000-0000-0000-0000-000000000001',current_date,false,2,0,1.5,3,0);
select public.remove_store_pl_record('af500000-0000-0000-0000-000000000012',
 'af200000-0000-0000-0000-000000000001',current_date,1,100,100);
reset role;
select pg_temp.check_pl_cost((select sum(cost_delta)=3 and sum(quantity_delta)=3 from public.store_pl_cost_movements
 where farm_id='af200000-0000-0000-0000-000000000001'),'Two purchases use current weighted-average carrying cost');
set local role authenticated;
select public.remove_store_pl_record('af500000-0000-0000-0000-000000000013',
 'af200000-0000-0000-0000-000000000001',current_date,3,0,0);
-- Paise rounding conserves the entire bill across tiny allocations.
select public.save_store_pl_record('af500000-0000-0000-0000-000000000020',
 'af200000-0000-0000-0000-000000000001',current_date,false,2,1,0.005,0.01,0);
select public.remove_store_pl_record('af500000-0000-0000-0000-000000000021',
 'af200000-0000-0000-0000-000000000001',current_date,1,0,0);
select public.remove_store_pl_record('af500000-0000-0000-0000-000000000022',
 'af200000-0000-0000-0000-000000000001',current_date,1,0,0);
select public.remove_store_pl_record('af500000-0000-0000-0000-000000000023',
 'af200000-0000-0000-0000-000000000001',current_date,1,0,0);
reset role;
select pg_temp.check_pl_cost((select sum(cost_delta)=0 and sum(quantity_delta)=0 from public.store_pl_cost_movements
 where farm_id='af200000-0000-0000-0000-000000000001'),'All paise conserved after fractional allocations');
select pg_temp.check_pl_cost((select cost_delta=-0.01 from public.store_pl_cost_movements
 where store_pl_record_id='af500000-0000-0000-0000-000000000022'),'Half-paise allocation rounds up exactly');
-- Owner-only aggregate removal, including exact retries.
set local role authenticated;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin
  perform public.remove_store_pl_record('af500000-0000-0000-0000-000000000021',
   'af200000-0000-0000-0000-000000000001',current_date,1,0,0);
  raise exception 'FAILED: manager removal retry accepted';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.remove_store_pl_record(gen_random_uuid(),'af200000-0000-0000-0000-000000000001',current_date,1,0,0);
  raise exception 'FAILED: foreign owner aggregate removal accepted';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
