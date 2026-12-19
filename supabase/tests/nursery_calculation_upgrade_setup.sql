\set ON_ERROR_STOP on
-- Run after the first nursery repair and before crop-scoped feed migration.
begin;
set local time zone 'Asia/Kolkata';
insert into auth.users(id,phone,raw_user_meta_data) values ('ac010000-0000-0000-0000-000000000002','+919700009911','{"full_name":"Crop metadata upgrade"}');
insert into public.farms(id,name,owner_user_id,timezone) values ('ac020000-0000-0000-0000-000000000002','Crop metadata upgrade','ac010000-0000-0000-0000-000000000002','Asia/Kolkata');
select set_config('request.jwt.claim.sub','ac010000-0000-0000-0000-000000000002',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','ac030000-0000-0000-0000-000000000002','farm_id','ac020000-0000-0000-0000-000000000002','name','Metadata pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.start_pond_crop('ac030000-0000-0000-0000-000000000002','ac040000-0000-0000-0000-000000000002',100000,current_date-25,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0,false,'Upgrade');
select public.add_inventory_purchase('ac050000-0000-0000-0000-000000000002','ac020000-0000-0000-0000-000000000002','Feed','Avanti','Avanti',2,4,'bags',25,'bags',2500) item \gset
select public.save_pond_record_entries('ac030000-0000-0000-0000-000000000002',true,jsonb_build_array(jsonb_build_object('id','ac060000-0000-0000-0000-000000000002','date',current_date,'session',1,'name','Feed','quantity',12,'inventory_product_id',:'item')));
insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,notes,entered_by) values ('ac030000-0000-0000-0000-000000000002',current_date,'08:00',false,'Preserve details',auth.uid());
select public.save_sampling_observation('ac030000-0000-0000-0000-000000000002','ac070000-0000-0000-0000-000000000002',current_date,50,'Preserve sample',null);
select public.close_pond_cycle('ac030000-0000-0000-0000-000000000002');
reset role;
create table if not exists public.nursery_calculation_upgrade_fixture(payload jsonb);
truncate public.nursery_calculation_upgrade_fixture;
insert into public.nursery_calculation_upgrade_fixture select jsonb_build_object(
 'usage',(select to_jsonb(u)-'source_key' from public.inventory_usage u where pond_id='ac030000-0000-0000-0000-000000000002'),
 'receipt',(select to_jsonb(r) from public.inventory_receipts r where id='ac050000-0000-0000-0000-000000000002'),
 'allocation',(select jsonb_agg(to_jsonb(a) order by a.id) from public.inventory_allocations a join public.inventory_usage u on u.id=a.usage_id where u.pond_id='ac030000-0000-0000-0000-000000000002'),
 'feed',(select to_jsonb(e) from public.pond_feed_entries e where id='ac060000-0000-0000-0000-000000000002'),
 'sample',(select to_jsonb(c) from public.count_samples c where id='ac070000-0000-0000-0000-000000000002'));
commit;
