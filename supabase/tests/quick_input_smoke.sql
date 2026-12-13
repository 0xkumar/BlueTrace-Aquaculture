\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.denied(statement text) returns void language plpgsql security invoker as $$
begin begin execute statement; exception when others then return; end; raise exception 'Unexpectedly allowed: %',statement; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('d1000000-0000-0000-0000-000000000001','+919800000001','{"full_name":"Quick Farmer"}'),
 ('d1000000-0000-0000-0000-000000000002','+919800000002','{"full_name":"Other Farmer"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('d2000000-0000-0000-0000-000000000001','Quick Farm','d1000000-0000-0000-0000-000000000001','UTC');
insert into public.feed_products(id,brand,product_name) values
 ('d3000000-0000-0000-0000-000000000001','Test','Feed'),
 ('d3000000-0000-0000-0000-000000000002','Test','No price');
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin) values
 ('d3000000-0000-0000-0000-000000000001',50,current_date-10,'d1000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','d1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.ponds(id,farm_id,name,species,purchased_pl,created_by,boundary_geojson,check_tray_count,planned_total_seed,planned_stocking_date,hatchery_name) values
 ('d4000000-0000-0000-0000-000000000001','d2000000-0000-0000-0000-000000000001','Quick Pond','VANNAMEI',0,auth.uid(),
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}',4,12000,current_date-2,'Named Hatchery');
select pg_temp.assert_true((select stocking_date is null and total_stocked_pl=0 from public.ponds where name='Quick Pond'),'Creating a pond does not start the crop');
select pg_temp.assert_true((select count(*)=0 from public.pond_crop_cycles),'No crop invented during pond setup');
select pg_temp.denied($$select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000001',array[0,0,0,0],10)$$);
select public.start_quick_cycle('d4000000-0000-0000-0000-000000000001');
select public.start_quick_cycle('d4000000-0000-0000-0000-000000000001');
select pg_temp.assert_true((select count(*)=1 from public.pond_crop_cycles),'Start retry creates one crop');
select pg_temp.assert_true((select total_stocked_pl=12000 from public.ponds where name='Quick Pond'),'Seed total includes the user supplied bonus');
select pg_temp.assert_true((select source_kind='EXTERNAL' and supplier_name='Named Hatchery' from public.pond_seed_stockings),'Typed hatchery is not falsely verified');
-- PostgreSQL's calendar can lag the farm by a day. A valid local-today
-- sample must save, while tomorrow in the farm's timezone must still fail.
reset role;
set local timezone to 'Pacific/Honolulu';
update public.farms set timezone='Pacific/Kiritimati' where name='Quick Farm';
set local role authenticated;
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
values ('d4000000-0000-0000-0000-000000000001',
        (now() at time zone 'Pacific/Kiritimati')::date,75,auth.uid());
select pg_temp.assert_true(
  (select sample_date > current_date and count_value=75 from public.count_samples where pond_id='d4000000-0000-0000-0000-000000000001'),
  'Sampling uses the farm date across the database midnight');
select pg_temp.denied($$insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
  values ('d4000000-0000-0000-0000-000000000001',
          (now() at time zone 'Pacific/Kiritimati')::date+1,76,auth.uid())$$);
reset role;
set local timezone to 'UTC';
update public.farms set timezone='UTC' where name='Quick Farm';
set local role authenticated;

select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000001',array[0,0,0,0],10);
select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000001',array[0,0,0,0],10);
select pg_temp.assert_true((select count(*)=1 and sum(quantity_kg)=10 from public.pond_feed_entries),'Total-only feed and retries counted once');
select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000001',array[1,2,3,0],10);
select pg_temp.assert_true((select sum(quantity_kg)=10 from public.pond_feed_entries),'Optional breakdown does not add to daily total');
select pg_temp.assert_true((select quantity_kg=4 and session_label='Daily balance' from public.pond_feed_entries where session_number=5),'Only unallocated feed is the daily balance');
select pg_temp.denied($$select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000002',array[0,0,0,0],20)$$);
select pg_temp.assert_true((select count(*)=4 and sum(quantity_kg)=10 from public.pond_feed_entries),'Failed pricing rolls back the whole daily save');
select pg_temp.denied($$select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000001',array[20,0,0,0],10)$$);
select pg_temp.denied($$select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000001',array[0,0,0,0],'NaN')$$);

insert into public.pond_tray_checks(id,pond_id,feeding_at,checking_at,readings,entered_by) values
 ('d5000000-0000-0000-0000-000000000001','d4000000-0000-0000-0000-000000000001',now()-interval '2 hours',now()-interval '1 hour',array['EMPTY','FEW','LOT','EMPTY'],auth.uid());
select pg_temp.assert_true((select crop_id is not null and cardinality(readings)=4 from public.pond_tray_checks),'Tray check captures four readings and authoritative crop');
insert into public.pond_application_entries(
  pond_id,application_date,display_name_snapshot,quantity,unit,amount,
  treatment_date,product_type,entered_by)
values ('d4000000-0000-0000-0000-000000000001',now(),'Manual Treatment',null,'L',null,
        current_date-1,'LIQUID',auth.uid());
select pg_temp.assert_true(
  (select quantity is null and treatment_date=current_date-1 and product_type='LIQUID'
   from public.pond_application_entries where display_name_snapshot='Manual Treatment'),
  'Manual treatment saves its selected date and optional quantity');
insert into public.pond_application_entries(
  pond_id,application_date,display_name_snapshot,quantity,unit,amount,entered_by)
values ('d4000000-0000-0000-0000-000000000001',now(),'Catalog Treatment',2,'kg',25,auth.uid());
select pg_temp.assert_true(
  (select treatment_date=current_date and quantity=2
   from public.pond_application_entries where display_name_snapshot='Catalog Treatment'),
  'Existing catalog entries receive the farm date');
select pg_temp.denied($$insert into public.pond_application_entries(
  pond_id,application_date,display_name_snapshot,quantity,unit,amount,
  treatment_date,product_type,entered_by)
  values ('d4000000-0000-0000-0000-000000000001',now(),'Future Treatment',null,'kg',null,
          current_date+1,'POWDER',auth.uid())$$);
select pg_temp.denied($$insert into public.pond_tray_checks(pond_id,feeding_at,checking_at,readings,entered_by) values('d4000000-0000-0000-0000-000000000001',now()-interval '2 hours',now()-interval '1 hour',array['EMPTY'],auth.uid())$$);
select pg_temp.denied($$insert into public.pond_tray_checks(pond_id,feeding_at,checking_at,readings,entered_by) values('d4000000-0000-0000-0000-000000000001',now()-interval '2 hours',now()-interval '1 hour',array['EMPTY','FEW',null,'LOT'],auth.uid())$$);
select pg_temp.denied($$insert into public.pond_tray_checks(pond_id,feeding_at,checking_at,readings,entered_by) values('d4000000-0000-0000-0000-000000000001',now(),now()+interval '1 hour',array['EMPTY','FEW','LOT','EMPTY'],auth.uid())$$);
insert into public.pond_water_reports(
 pond_id,report_date,ph,dissolved_oxygen,salinity,temperature,total_alkalinity,bicarbonates,
 calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,ionised_ammonia,un_ionised_ammonia,nitrites,days_of_culture,pond_area_acres,water_depth_feet,
 entered_by)
 values('d4000000-0000-0000-0000-000000000001',current_date,7.8,5.2,18,29,120,140,
 360,1000,1300,180,220,0.1,0.08,0.02,2,999,999,5,auth.uid());
select pg_temp.assert_true(
  (select days_of_culture=3 and pond_area_acres>0 and pond_area_acres<>999 and nitrates is null
          and nitrites=2 and ionised_ammonia=0.08 and un_ionised_ammonia=0.02
   from public.pond_water_reports where pond_id='d4000000-0000-0000-0000-000000000001'),
  'Water report stores calculated DOC and mapped area with both ammonia fractions');
select pg_temp.denied($$insert into public.pond_water_reports(
 pond_id,report_date,ph,salinity,total_alkalinity,bicarbonates,calcium,magnesium,
 total_hardness,potassium,sodium,total_ammonia,ionised_ammonia,un_ionised_ammonia,
 water_depth_feet,entered_by)
 values('d4000000-0000-0000-0000-000000000001',current_date,7.8,18,120,140,360,1000,
 1300,180,220,0.1,0.08,0.02,5,auth.uid())$$);
select pg_temp.denied($$insert into public.pond_water_reports(
 pond_id,report_date,ph,salinity,total_alkalinity,bicarbonates,calcium,magnesium,
 total_hardness,potassium,sodium,total_ammonia,ionised_ammonia,un_ionised_ammonia,
 nitrites,water_depth_feet,entered_by)
 values('d4000000-0000-0000-0000-000000000001',current_date,7.8,18,120,140,360,1000,
 1300,180,220,0.1,0.08,0.02,2,0,auth.uid())$$);
select pg_temp.assert_true(
  (select total_green_colonies is null and total_yellow_colonies is null
   from public.pond_water_reports where pond_id='d4000000-0000-0000-0000-000000000001'),
  'New water report omits Vibrio colony values');
insert into public.pond_vibrio_reports(
 pond_id,report_date,yellow_colonies,green_colonies,total_bacteria_count,notes,entered_by)
 values('d4000000-0000-0000-0000-000000000001',current_date,10,5,100,'Lab sample',auth.uid());
select pg_temp.assert_true(
  (select total_vibrio_count=15 and crop_id is not null and notes='Lab sample'
   from public.pond_vibrio_reports where pond_id='d4000000-0000-0000-0000-000000000001'),
  'Vibrio total is generated and linked to the active crop');
insert into public.pond_harvest_records(pond_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,entered_by)
 values('d4000000-0000-0000-0000-000000000001',current_date,true,80,40,250,20000,auth.uid());
select pg_temp.assert_true((select status='ACTIVE' from public.ponds where name='Quick Pond'),'Partial harvest keeps cycle open');

reset role;
select set_config('request.jwt.claim.sub','d1000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select pg_temp.assert_true((select count(*)=0 from public.pond_tray_checks),'Other farmer cannot read tray checks');
select pg_temp.assert_true((select count(*)=0 from public.pond_water_reports),'Other farmer cannot read water reports');
do $$ begin
  begin
    insert into public.pond_water_reports(
      pond_id,report_date,ph,salinity,total_alkalinity,bicarbonates,calcium,
      magnesium,total_hardness,potassium,sodium,total_ammonia,
      ionised_ammonia,un_ionised_ammonia,nitrites,water_depth_feet,entered_by)
    values('d4000000-0000-0000-0000-000000000001',current_date,8,18,120,140,
      360,1000,1300,180,220,0.1,0.08,0.02,2,5,auth.uid());
    raise exception 'Cross-owner water insert unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
end $$;
select pg_temp.assert_true((select count(*)=0 from public.pond_vibrio_reports),'Other farmer cannot read Vibrio reports');
select pg_temp.assert_true((select count(*)=0 from public.pond_harvest_records),'Other farmer cannot read harvest records');
select pg_temp.denied($$select public.close_pond_cycle('d4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$select public.start_quick_cycle('d4000000-0000-0000-0000-000000000001')$$);
select pg_temp.denied($$select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date,'d3000000-0000-0000-0000-000000000001',array[0,0,0,0],10)$$);
select pg_temp.denied($$insert into public.pond_water_reports(pond_id,report_date,ph,dissolved_oxygen,salinity,temperature,total_alkalinity,bicarbonates,calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,nitrates,entered_by) values('d4000000-0000-0000-0000-000000000001',current_date,8,5,20,29,120,140,360,1000,1300,180,220,0.1,2,auth.uid())$$);
reset role;
select set_config('request.jwt.claim.sub','d1000000-0000-0000-0000-000000000001',true);
-- A farm date on the other side of UTC midnight is still its feeding day.
update public.farms set timezone=case when extract(hour from now())>=10 then 'Pacific/Kiritimati' else 'Etc/GMT+12' end;
set local role authenticated;
select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',
 (select (now() at time zone timezone)::date from public.farms where name='Quick Farm'),
 'd3000000-0000-0000-0000-000000000001',array[0,0,0,0],2);
select pg_temp.assert_true((select sum(quantity_kg)=2 from public.pond_feed_entries where feed_date<>current_date),'Feed follows the farm date across UTC midnight');
reset role;
update public.farms set timezone='UTC';
-- A missed feeding can be entered for yesterday without changing today's feed.
set local role authenticated;
select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date-1,
 'd3000000-0000-0000-0000-000000000001',array[1,0,0,0],1);
select pg_temp.assert_true((select sum(quantity_kg)=1 from public.pond_feed_entries where feed_date=current_date-1),'Yesterday feed is accepted');
select pg_temp.denied($$select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',current_date+1,'d3000000-0000-0000-0000-000000000001',array[1,0,0,0],1)$$);
reset role;
update public.pond_feed_entries set created_at=now()-interval '49 hours';
set local role authenticated;
select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',
  current_date,'d3000000-0000-0000-0000-000000000001',array[0,0,0,0],10);
select pg_temp.assert_true(
  (select sum(quantity_kg)=10 from public.pond_feed_entries
   where feed_date=current_date),
  'Active-crop feed can be corrected after 48 hours');
reset role;
update public.feed_products set active=false
where id='d3000000-0000-0000-0000-000000000001';
set local role authenticated;
select public.record_daily_feed('d4000000-0000-0000-0000-000000000001',
  current_date-1,'d3000000-0000-0000-0000-000000000001',
  array[0,2,0,0],2);
select pg_temp.assert_true(
  (select count(*)=1 and sum(quantity_kg)=2 from public.pond_feed_entries
   where feed_date=current_date-1) and
  (select session_number=2 from public.pond_feed_entries
   where feed_date=current_date-1),
  'Historical feed keeps its original product after deactivation');
select public.close_pond_cycle('d4000000-0000-0000-0000-000000000001');
select public.close_pond_cycle('d4000000-0000-0000-0000-000000000001');
select pg_temp.assert_true((select closed_at is not null from public.pond_crop_cycles),'Cycle closed once');
select pg_temp.assert_true((select count(*)=1 from public.pond_water_reports),'Closing preserves records');
select pg_temp.assert_true((select count(*)=1 from public.pond_vibrio_reports),'Closing preserves Vibrio reports');
select pg_temp.denied($$insert into public.pond_vibrio_reports(pond_id,report_date,yellow_colonies,green_colonies,total_bacteria_count,entered_by) values('d4000000-0000-0000-0000-000000000001',current_date,1,2,10,auth.uid())$$);
select pg_temp.denied($$insert into public.pond_water_reports(pond_id,report_date,ph,dissolved_oxygen,salinity,temperature,total_alkalinity,bicarbonates,calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,nitrates,entered_by) values('d4000000-0000-0000-0000-000000000001',current_date,8,5,20,29,120,140,360,1000,1300,180,220,0.1,2,auth.uid())$$);
select pg_temp.denied($$insert into public.count_samples(pond_id,sample_date,count_value,entered_by) values('d4000000-0000-0000-0000-000000000001',current_date,50,auth.uid())$$);
rollback;
\echo 'Quick Input database checks passed.'
