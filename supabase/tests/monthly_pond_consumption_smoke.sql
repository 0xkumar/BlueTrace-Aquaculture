\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_monthly(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.total_monthly(report jsonb) returns numeric language sql as $$
 select coalesce(sum((p->>'total_cost')::numeric),0) from jsonb_array_elements(report->'ponds') p $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('b8e10000-0000-0000-0000-000000000001','+919700008681','{"full_name":"Monthly owner"}'),
 ('b8e10000-0000-0000-0000-000000000002','+919700008682','{"full_name":"Monthly manager"}'),
 ('b8e10000-0000-0000-0000-000000000003','+919700008683','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('b8e20000-0000-0000-0000-000000000001','Monthly farm','b8e10000-0000-0000-0000-000000000001','Asia/Kolkata');
select date_trunc('month',current_date)::date month_start \gset
select set_config('request.jwt.claim.sub','b8e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','b8e30000-0000-0000-0000-000000000001','farm_id','b8e20000-0000-0000-0000-000000000001',
 'name','Pond A','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_store_pl_record('b8e40000-0000-0000-0000-000000000001','b8e20000-0000-0000-0000-000000000001',
 current_date,false,500000,0,0.002,1000,100);
select public.start_pond_cycle('b8e30000-0000-0000-0000-000000000001','b8e50000-0000-0000-0000-000000000001',
 500000,(:'month_start'::date-interval '2 months')::date,:'month_start',3,'Test','VANNAMEI',0,true);
select public.add_inventory_purchase('b8e60000-0000-0000-0000-000000000001','b8e20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,4,'bags',25,'bags',2500) feed_item \gset
select public.add_inventory_purchase('b8e60000-0000-0000-0000-000000000002','b8e20000-0000-0000-0000-000000000001',
 'Probiotics','Monthly Bio',null,null,30,'kg',1,'packets',600) bio_item \gset
select public.save_pond_record_entries('b8e30000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','b8e70000-0000-0000-0000-000000000001','date',:'month_start','session',1,
 'name','Avanthi Feed 2','quantity',5,'inventory_product_id',:'feed_item')));
select public.save_pond_record_entries('b8e30000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','b8e70000-0000-0000-0000-000000000002','date',:'month_start',
 'name','Monthly Bio','quantity',1,'inventory_product_id',:'bio_item')));
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values
 ('b8e30000-0000-0000-0000-000000000001',:'month_start','Transportation',200,auth.uid()),
 ('b8e30000-0000-0000-0000-000000000001',:'month_start','Electricity',40,auth.uid());
select pg_temp.check_monthly(pg_temp.total_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start'))=760,'Feed, applications, transport and electricity summed by actual month');
select pg_temp.check_monthly(pg_temp.total_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',(:'month_start'::date-interval '2 months')::date))=1100,'PL allocated once including landed transport in stocking month');
select public.save_pond_record_entries('b8e30000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','b8e70000-0000-0000-0000-000000000002','date',:'month_start'::date-1,
 'name','Monthly Bio','quantity',1,'inventory_product_id',:'bio_item',
 'expected_revision',(select updated_at from public.pond_application_entries where id='b8e70000-0000-0000-0000-000000000002'))));
select pg_temp.check_monthly(pg_temp.total_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start'))=740,'Date correction removes cost from old month');
select pg_temp.check_monthly(pg_temp.total_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start'::date-1))=20,'Date correction adds cost to new month');
select pg_temp.check_monthly((select remaining=29 from public.inventory_receipts where id='b8e60000-0000-0000-0000-000000000002'),'Date-only correction preserves stock allocation');
select pg_temp.check_monthly((select sum((e->>'amount')::numeric)=740 from jsonb_array_elements(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start','b8e30000-0000-0000-0000-000000000001')->'entries') e),'Detail reconciles exactly to summary');
-- Preparation is reported before stocking and remains in its expense month after binding.
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','b8e30000-0000-0000-0000-000000000002','farm_id','b8e20000-0000-0000-0000-000000000001',
 'name','Preparation Pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_pond_record_entries('b8e30000-0000-0000-0000-000000000002',false,jsonb_build_array(jsonb_build_object(
 'id','b8e70000-0000-0000-0000-000000000003','date',:'month_start'::date-1,
 'name','Monthly Bio','quantity',1,'inventory_product_id',:'bio_item')));
select pg_temp.check_monthly(jsonb_array_length(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start'::date-1)->'ponds')=2,'Preparation expenses are included in their month and separate pond');
-- Deleting the corrected record removes only its original expense once.
select public.delete_pond_record_entry('b8e30000-0000-0000-0000-000000000001',false,'b8e70000-0000-0000-0000-000000000002',
 (select updated_at from public.pond_application_entries where id='b8e70000-0000-0000-0000-000000000002'));
select pg_temp.check_monthly(pg_temp.total_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start'::date-1))=20,'Deleted application disappears from corrected month');
-- Legacy timestamp-only applications predate Store-only writes. Temporarily
-- disable that single newer trigger in this rolled-back fixture.
reset role;
alter table public.pond_application_entries disable trigger require_store_treatment_product;
insert into public.pond_application_entries(id,pond_id,application_date,display_name_snapshot,quantity,unit,amount,currency,entered_by)
 values ('b8e70000-0000-0000-0000-000000000004','b8e30000-0000-0000-0000-000000000001',
 (:'month_start'::date::timestamp at time zone 'Asia/Kolkata')+interval '15 minutes','Legacy application',1,'L',999,'INR','b8e10000-0000-0000-0000-000000000001');
-- Simulate an imported legacy row after the current date trigger ran.
update public.pond_application_entries set treatment_date=null where id='b8e70000-0000-0000-0000-000000000004';
alter table public.pond_application_entries enable trigger require_store_treatment_product;
insert into public.manual_expenses(pond_id,expense_date,category,amount,currency,entered_by)
 values ('b8e30000-0000-0000-0000-000000000002',:'month_start','Electricity',10,'USD','b8e10000-0000-0000-0000-000000000001');
set local time zone 'UTC';
set local role authenticated;
select pg_temp.check_monthly((select count(*)=1 and bool_and((e->>'has_unpriced')::boolean) and bool_and(e->'amount'='null'::jsonb)
 from jsonb_array_elements(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start','b8e30000-0000-0000-0000-000000000001')->'entries') e
 where e->>'id'='application:b8e70000-0000-0000-0000-000000000004'),'Timestamp fallback uses farm month and outside price stays unpriced');
select pg_temp.check_monthly((select count(*)=1 and bool_and((e->>'has_unpriced')::boolean) and bool_and(e->'amount'='null'::jsonb)
 from jsonb_array_elements(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start','b8e30000-0000-0000-0000-000000000002')->'entries') e),'Unsupported currency remains visible without adding USD as INR');
set local time zone 'Asia/Kolkata';
-- Transfer valuation is history, not a second purchase or usage.
select public.shift_nursery_crop('b8e80000-0000-0000-0000-000000000001',
 'b8e30000-0000-0000-0000-000000000001',null,jsonb_build_object(
 'name','Pond B','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.01,16],[81.011,16],[81.011,16.001],[81.01,16]]]}'::jsonb
 ),100000,current_date) destination_b \gset
select pg_temp.check_monthly(pg_temp.total_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start'))=740,'Nursery transfer does not add inherited costs again');
-- Closed cycles stay visible; overlapping historical windows cannot duplicate records.
reset role;
update public.pond_crop_cycles set closed_at=now() where id='b8e50000-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.check_monthly(pg_temp.total_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start'))=740,'Closed-cycle expenses remain visible');
select pg_temp.check_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001','2024-02-29')->>'month'='2024-02-01','Leap-day month normalizes and stays selectable even empty');
select pg_temp.check_monthly(jsonb_array_length(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001','2024-02-29')->'ponds')=0,'Empty month does not fall back to a different month');
reset role;
insert into public.farm_members(farm_id,user_id,role,can_view_financials) values ('b8e20000-0000-0000-0000-000000000001','b8e10000-0000-0000-0000-000000000002','MANAGER',false);
select set_config('request.jwt.claim.sub','b8e10000-0000-0000-0000-000000000002',true);
set local role authenticated;
select pg_temp.check_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001')->>'can_view_financials'='false','Restricted manager receives explicit permission state');
select pg_temp.check_monthly(jsonb_array_length(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001')->'ponds')=0,'Restricted manager receives no financial rows');
reset role;
update public.farm_members set can_view_financials=true where user_id='b8e10000-0000-0000-0000-000000000002';
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level)
 select id,'b8e30000-0000-0000-0000-000000000002','READ' from public.farm_members where user_id='b8e10000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.check_monthly(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start')->>'partial_access'='true','Partial financial scope is explicit');
select pg_temp.check_monthly((select count(*)=1 and bool_and(p->>'pond_id'='b8e30000-0000-0000-0000-000000000002') from jsonb_array_elements(public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',:'month_start')->'ponds') p),'Restricted pond rows and their totals are not leaked');
do $$ begin
 begin perform public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001',null,'b8e30000-0000-0000-0000-000000000001'); raise exception 'FAILED: restricted detail access';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','b8e10000-0000-0000-0000-000000000003',true);
set local role authenticated;
do $$ begin
 begin perform public.get_store_monthly_consumption('b8e20000-0000-0000-0000-000000000001'); raise exception 'FAILED: cross farm financial access';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
