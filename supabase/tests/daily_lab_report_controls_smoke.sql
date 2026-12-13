\set ON_ERROR_STOP on
begin;
-- Use a separate namespace from the persistent PL landed-cost fixtures.
set local time zone 'Asia/Kolkata';
create function pg_temp.assert_lab(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ef100000-0000-0000-0000-000000000001','+919700008911','{"full_name":"Lab owner"}'),
 ('ef100000-0000-0000-0000-000000000002','+919700008912','{"full_name":"Other lab owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('ef200000-0000-0000-0000-000000000001','Lab farm','ef100000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','ef100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','ef300000-0000-0000-0000-000000000001',
 'farm_id','ef200000-0000-0000-0000-000000000001','name','Lab pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('ef300000-0000-0000-0000-000000000001','ef400000-0000-0000-0000-000000000001',125000,current_date-87,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0);
create temporary table metric_before as select * from public.get_pond_operational_metrics('ef300000-0000-0000-0000-000000000001');
create function pg_temp.water(p_id uuid,p_day date,p_ph numeric) returns void language sql as $$
 insert into public.pond_water_reports(id,pond_id,report_date,ph,salinity,carbonates,bicarbonates,total_alkalinity,calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,un_ionised_ammonia,nitrites,chloride,notes,entered_by)
 values(p_id,'ef300000-0000-0000-0000-000000000001',p_day,p_ph,15,10,120,130,40,80,429.32,20,200,0.1,0.0123,0.2,500,'Legacy note',auth.uid()); $$;
create function pg_temp.micro(p_id uuid,p_day date,p_yellow numeric,p_green numeric) returns void language sql as $$
 insert into public.pond_vibrio_reports(id,pond_id,report_date,yellow_colonies,green_colonies,total_bacteria_count,notes,entered_by)
 values(p_id,'ef300000-0000-0000-0000-000000000001',p_day,p_yellow,p_green,100,'Legacy note',auth.uid()); $$;
select pg_temp.water('ef500000-0000-0000-0000-000000000001',current_date,8);
select pg_temp.micro('ef600000-0000-0000-0000-000000000001',current_date,20,5);
select pg_temp.assert_lab((select count(*)=1 from public.pond_water_reports), 'One water report accepted');
select pg_temp.assert_lab((select count(*)=1 from public.pond_vibrio_reports), 'One microbiology report accepted independently');
do $$ begin
 begin perform pg_temp.water('ef500000-0000-0000-0000-000000000002',current_date,7.5);
 raise exception 'FAILED: duplicate water'; exception when sqlstate '22023' then
  if sqlerrm not like 'Only one report of this type per pond per day.%' then raise; end if; end;
 begin perform pg_temp.micro('ef600000-0000-0000-0000-000000000002',current_date,30,2);
 raise exception 'FAILED: duplicate microbiology'; exception when sqlstate '22023' then
  if sqlerrm not like 'Only one report of this type per pond per day.%' then raise; end if; end;
end $$;
select pg_temp.water('ef500000-0000-0000-0000-000000000003',current_date-1,7.8);
select pg_temp.micro('ef600000-0000-0000-0000-000000000003',current_date-1,10,2);
do $$ declare rev timestamptz; begin
 select updated_at into rev from public.pond_water_reports where id='ef500000-0000-0000-0000-000000000003';
 begin perform public.update_daily_report_observation('water','ef300000-0000-0000-0000-000000000001',jsonb_build_object('id','ef500000-0000-0000-0000-000000000003','report_date',current_date,'expected_revision',rev));
 raise exception 'FAILED: conflicting water date'; exception when sqlstate '22023' then null; end;
 select updated_at into rev from public.pond_vibrio_reports where id='ef600000-0000-0000-0000-000000000003';
 begin perform public.update_daily_report_observation('microbiology','ef300000-0000-0000-0000-000000000001',jsonb_build_object('id','ef600000-0000-0000-0000-000000000003','report_date',current_date,'expected_revision',rev));
 raise exception 'FAILED: conflicting microbiology date'; exception when sqlstate '22023' then null; end;
end $$;
select public.update_daily_report_observation('water','ef300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id','ef500000-0000-0000-0000-000000000001','report_date',current_date,'ph',7.5,
 'expected_revision',(select updated_at from public.pond_water_reports where id='ef500000-0000-0000-0000-000000000001')));
select public.update_daily_report_observation('microbiology','ef300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id','ef600000-0000-0000-0000-000000000001','report_date',current_date,'yellow_colonies',25,
 'expected_revision',(select updated_at from public.pond_vibrio_reports where id='ef600000-0000-0000-0000-000000000001')));
select pg_temp.assert_lab((select ph=7.5 and chloride=500 and notes='Legacy note' and days_of_culture=87
 from public.pond_water_reports where id='ef500000-0000-0000-0000-000000000001'), 'Water correction retains hidden context and recalculates DOC');
select pg_temp.assert_lab((select yellow_colonies=25 and green_colonies=5 and total_vibrio_count=30 and total_bacteria_count=100 and notes='Legacy note'
 from public.pond_vibrio_reports where id='ef600000-0000-0000-0000-000000000001'), 'Microbiology correction retains old plate count and recalculates total');
do $$ begin
 begin perform public.update_daily_report_observation('water','ef300000-0000-0000-0000-000000000001',jsonb_build_object(
  'id','ef500000-0000-0000-0000-000000000001','report_date',current_date,'ph',9,'expected_revision','2000-01-01T00:00:00Z'));
 raise exception 'FAILED: stale water edit'; exception when sqlstate '40001' then null; end;
end $$;
select public.delete_daily_report_observation('ef300000-0000-0000-0000-000000000001','water','ef500000-0000-0000-0000-000000000001',
 (select updated_at from public.pond_water_reports where id='ef500000-0000-0000-0000-000000000001'));
select public.delete_daily_report_observation('ef300000-0000-0000-0000-000000000001','microbiology','ef600000-0000-0000-0000-000000000001',
 (select updated_at from public.pond_vibrio_reports where id='ef600000-0000-0000-0000-000000000001'));
select public.delete_daily_report_observation('ef300000-0000-0000-0000-000000000001','water','ef500000-0000-0000-0000-000000000001',null);
select pg_temp.assert_lab((select count(*)=1 and max(report_date)=current_date-1 from public.pond_water_reports), 'Water deletion leaves only previous day');
select pg_temp.assert_lab((select count(*)=1 and max(report_date)=current_date-1 from public.pond_vibrio_reports), 'Microbiology deletion leaves only previous day');
select pg_temp.assert_lab((select jsonb_array_length(public.get_pond_cycle_history('ef300000-0000-0000-0000-000000000001','ef400000-0000-0000-0000-000000000001')->'water_reports')=1), 'Cycle history removes water report');
select pg_temp.assert_lab((select jsonb_array_length(public.get_pond_cycle_history('ef300000-0000-0000-0000-000000000001','ef400000-0000-0000-0000-000000000001')->'microbiology_reports')=1), 'Cycle history removes microbiology report');
do $$ begin
 begin perform pg_temp.water('ef500000-0000-0000-0000-000000000001',current_date,8);
 raise exception 'FAILED: deleted water ID restored'; exception when sqlstate '40001' then null; end;
 begin perform pg_temp.micro('ef600000-0000-0000-0000-000000000001',current_date,20,5);
 raise exception 'FAILED: deleted microbiology ID restored'; exception when sqlstate '40001' then null; end;
end $$;
select pg_temp.water('ef500000-0000-0000-0000-000000000004',current_date,8.2);
select pg_temp.micro('ef600000-0000-0000-0000-000000000004',current_date,5,5);
select pg_temp.assert_lab((select m.estimated_biomass_kg is not distinct from b.estimated_biomass_kg and m.fcr is not distinct from b.fcr
 from public.get_pond_operational_metrics('ef300000-0000-0000-0000-000000000001') m cross join metric_before b), 'Report corrections do not invent feed/sample metrics');
select set_config('request.jwt.claim.sub','ef100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.delete_daily_report_observation('ef300000-0000-0000-0000-000000000001','water','ef500000-0000-0000-0000-000000000004',now());
 raise exception 'FAILED: foreign owner deleted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.assert_lab(not has_function_privilege('anon','public.delete_daily_report_observation(uuid,text,uuid,timestamptz)','EXECUTE'), 'Anonymous deletion disabled');
select pg_temp.assert_lab((select count(*)=2 from public.audit_logs where action='RECORD_DELETED' and entity_type in ('pond_water_report','pond_vibrio_report')), 'Each report deletion audited once');
rollback;
