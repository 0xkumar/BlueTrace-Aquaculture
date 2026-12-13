\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_sample(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('aa100000-0000-0000-0000-000000000001','+919700008801','{"full_name":"Sample owner"}'),
 ('aa100000-0000-0000-0000-000000000002','+919700008802','{"full_name":"Other sample owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('aa200000-0000-0000-0000-000000000001','Sample farm','aa100000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','aa100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','aa300000-0000-0000-0000-000000000001',
 'farm_id','aa200000-0000-0000-0000-000000000001','name','Sample pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('aa300000-0000-0000-0000-000000000001','aa400000-0000-0000-0000-000000000001',125000,current_date-87,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',1000);
select public.save_pond_record_entries('aa300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','aa600000-0000-0000-0000-000000000001','date',current_date,'session',1,'name','Outside feed','quantity',48.6)));
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000001',current_date-4,200,'Oldest',null);
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000002',current_date-2,100,'Middle',null);
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000003',current_date,50,'Latest',null);
select pg_temp.check_sample((select weekly_growth_g=35 and estimated_biomass_kg=2000 and estimated_population=100000 and (calculation_payload_json->>'doc')::int=87
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'DOC87 uses latest two retained samples and current feed');
-- Deleting the previous sample must change growth even if latest sample stays.
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000002',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000002'));
select pg_temp.check_sample((select weekly_growth_g=26.25 and estimated_biomass_kg=2000
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'Removed previous sample is excluded from weekly growth');
select updated_at::text as latest_revision from public.count_samples where id='aa500000-0000-0000-0000-000000000003' \gset
-- Exact-row edit changes biological estimates without adding a duplicate date.
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000003',current_date,40,'Corrected',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000003'));
select pg_temp.check_sample((select updated_at<> :'latest_revision'::timestamptz from public.count_samples where id='aa500000-0000-0000-0000-000000000003'), 'Sample revision changes even within one transaction');
select pg_temp.check_sample((select (calculation_payload_json->>'average_body_weight_g')::numeric=25 and weekly_growth_g=35
 and abs(fcr-((calculation_payload_json->>'total_feed_kg')::numeric/estimated_biomass_kg))<0.000001
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'Edited count updates weight, growth, biomass and FCR consistently');
do $$ begin
 begin perform public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000003','2000-01-01');
 raise exception 'FAILED: stale deletion'; exception when sqlstate '40001' then null; end;
 begin perform public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000003',current_date,60,'Stale','2000-01-01');
 raise exception 'FAILED: stale edit'; exception when sqlstate '40001' then null; end;
end $$;
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000003',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000003'));
select pg_temp.check_sample((select (calculation_payload_json->>'average_body_weight_g')::numeric=5 and weekly_growth_g is null
 and (calculation_payload_json->>'doc')::int=87
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'Deleting latest falls back to remaining sample at current DOC and clears unsupported growth');
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000001',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000001'));
select pg_temp.check_sample((select estimated_biomass_kg is null and fcr is null and weekly_growth_g is null
 and (calculation_payload_json->>'average_body_weight_g') is null and calculation_payload_json->>'waiting_for'='COUNT'
 and (calculation_payload_json->>'doc')::int=87
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'No remaining DOC87 sample cannot reuse removed sample snapshots');
-- Retry removal safely, but never restore a deleted ID from a stale editor.
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000003',null);
do $$ begin
 begin perform public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000003',current_date,50,'Stale',null);
 raise exception 'FAILED: deleted sample restored'; exception when sqlstate '40001' then null; end;
end $$;
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000004',current_date,50,'Fresh new sample',null);
select pg_temp.check_sample((select estimated_biomass_kg=2000 and weekly_growth_g is null
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'A fresh new sample after deletion works without resurrecting old growth');
select pg_temp.check_sample((select sum(quantity_kg)=48.6 from public.pond_feed_entries where pond_id='aa300000-0000-0000-0000-000000000001'), 'Sampling changes preserve feed quantities');
-- Tray edits/removals must not touch count, feed or growth values.
select public.save_feeding_tray_observations('aa300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object(
 'id','aa700000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',75,'readings',array['EMPTY','FEW','LOT'])));
select public.save_feeding_tray_observations('aa300000-0000-0000-0000-000000000001',jsonb_build_array(jsonb_build_object(
 'id','aa700000-0000-0000-0000-000000000001','feeding_date',current_date,'feed_number',1,'check_after_minutes',120,'readings',array['EMPTY','EMPTY','EMPTY'],
 'expected_revision',(select updated_at from public.pond_tray_checks where id='aa700000-0000-0000-0000-000000000001'))));
select public.delete_feeding_tray_observation('aa300000-0000-0000-0000-000000000001','aa700000-0000-0000-0000-000000000001',
 (select updated_at from public.pond_tray_checks where id='aa700000-0000-0000-0000-000000000001'));
select pg_temp.check_sample((select estimated_biomass_kg=2000 and weekly_growth_g is null and (calculation_payload_json->>'average_body_weight_g')::numeric=20
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'Tray edit/delete leaves accurate biology based on feed and count');
select pg_temp.check_sample((select count(*)=0 from public.pond_tray_checks where pond_id='aa300000-0000-0000-0000-000000000001'), 'Tray observation removed');
-- An older previous sample must also disappear from frozen/stale growth.
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000004',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000004'));
select public.save_pond_record_entries('aa300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','aa600000-0000-0000-0000-000000000002','date',current_date-8,'session',1,'name','Past feed','quantity',48.6)));
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000005',current_date-14,100,'Older',null);
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000006',current_date-7,50,'Stale latest',null);
select pg_temp.check_sample((select weekly_growth_g=10 and estimated_biomass_kg=2000
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'Frozen estimate has its own sampling interval');
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000005',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000005'));
select pg_temp.check_sample((select weekly_growth_g is null and estimated_biomass_kg=2000
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000001')), 'Frozen growth cannot retain a removed previous sample');
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000006',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000006'));
-- A separate DOC36 pond must return to its no-sample density model.
select public.create_pond_with_initial_costs(jsonb_build_object('id','aa300000-0000-0000-0000-000000000002',
 'farm_id','aa200000-0000-0000-0000-000000000001','name','DOC36 pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('aa300000-0000-0000-0000-000000000002','aa400000-0000-0000-0000-000000000002',125000,current_date-36,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',1000);
select public.save_pond_record_entries('aa300000-0000-0000-0000-000000000002',true,jsonb_build_array(
 jsonb_build_object('id','aa600000-0000-0000-0000-000000000003','date',current_date,'session',1,'name','DOC36 feed','quantity',48.6)));
create temporary table sample_density_baseline as select * from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000002');
select public.save_sampling_observation('aa300000-0000-0000-0000-000000000002','aa500000-0000-0000-0000-000000000007',current_date,50,'DOC36 sample',null);
select public.delete_sampling_observation('aa300000-0000-0000-0000-000000000002','aa500000-0000-0000-0000-000000000007',
 (select updated_at from public.count_samples where id='aa500000-0000-0000-0000-000000000007'));
select pg_temp.check_sample((select m.calculation_payload_json->>'method'='DENSITY_FEED'
 and (m.calculation_payload_json->>'doc')::int=36
 and m.estimated_biomass_kg is not distinct from b.estimated_biomass_kg
 and m.calculation_payload_json->>'average_body_weight_g' is not distinct from b.calculation_payload_json->>'average_body_weight_g'
 and m.weekly_growth_g is null
 from public.get_pond_operational_metrics('aa300000-0000-0000-0000-000000000002') m cross join sample_density_baseline b),
 'DOC36 deletion returns exactly to current DOC density model without a sample');
select set_config('request.jwt.claim.sub','aa100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.delete_sampling_observation('aa300000-0000-0000-0000-000000000001','aa500000-0000-0000-0000-000000000004',now());
 raise exception 'FAILED: another owner deleted sample'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_sample(not has_function_privilege('anon','public.delete_sampling_observation(uuid,uuid,timestamptz)','EXECUTE'), 'Anonymous cannot delete samples');
select pg_temp.check_sample((select count(*)=7 from public.audit_logs where action='RECORD_DELETED' and entity_type='count_sample'), 'Each deletion is audited exactly once');
select pg_temp.check_sample((select count(*)>0 from public.pond_metric_snapshots where calculation_payload_json->>'sampling_invalidated'='true'), 'Snapshots retained for audit but invalidated for current use');
rollback;
