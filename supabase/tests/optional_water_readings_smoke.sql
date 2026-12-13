\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.assert_water(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('af100000-0000-0000-0000-000000000001','+919700008921','{"full_name":"Water owner"}'),
 ('af100000-0000-0000-0000-000000000002','+919700008922','{"full_name":"Other water owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('af200000-0000-0000-0000-000000000001','Water farm','af100000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','af300000-0000-0000-0000-000000000001',
 'farm_id','af200000-0000-0000-0000-000000000001','name','Water pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000001',125000,current_date-87,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0);
-- All 32 combinations of provided and missing optional readings are accepted.
do $$ declare mask integer; begin
 for mask in 0..31 loop
  insert into public.pond_water_reports(pond_id,report_date,ph,salinity,carbonates,bicarbonates,total_alkalinity,calcium,magnesium,total_hardness,
   potassium,sodium,total_ammonia,un_ionised_ammonia,nitrites,chloride,notes,entered_by)
  values('af300000-0000-0000-0000-000000000001',current_date-mask,8,15,10,120,130,40,80,429.32,
   case when mask&1<>0 then 0 end,case when mask&2<>0 then 200 end,case when mask&4<>0 then 0.1 end,
   case when mask&8<>0 then 0.0123 end,case when mask&16<>0 then 0.2 end,500,'Feeding well',auth.uid());
 end loop;
end $$;
select pg_temp.assert_water((select count(*)=32 and count(potassium)=16 and count(sodium)=16 and count(total_ammonia)=16 and
 count(un_ionised_ammonia)=16 and count(nitrites)=16 from public.pond_water_reports),'All optional combinations preserve NULL');
select pg_temp.assert_water((select potassium=0 from public.pond_water_reports where report_date=current_date-1),'Measured zero is retained');
select pg_temp.assert_water((select potassium is null and sodium is null and total_ammonia is null and un_ionised_ammonia is null and nitrites is null
 from public.pond_water_reports where report_date=current_date),'Missing readings remain NULL');
-- A partial correction preserves hidden fields and updates only the visible note.
select public.update_daily_report_observation('water','af300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id',(select id from public.pond_water_reports where report_date=current_date-31),
 'report_date',current_date-31,'potassium',null,'sodium',null,'total_ammonia',null,'un_ionised_ammonia',null,'nitrites',null,'notes','Less active today','update_water_notes',true,
 'chloride',0,'entered_by','af100000-0000-0000-0000-000000000002',
 'expected_revision',(select updated_at from public.pond_water_reports where report_date=current_date-31)));
select pg_temp.assert_water((select potassium is null and sodium is null and total_ammonia is null and un_ionised_ammonia is null and nitrites is null
 and notes='Less active today' and chloride=500 and entered_by=auth.uid() and days_of_culture=56
 from public.pond_water_reports where report_date=current_date-31),'Correction clears optional readings and updates note without altering hidden identity or context');
select public.update_daily_report_observation('water','af300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id',(select id from public.pond_water_reports where report_date=current_date-31),
 'report_date',current_date-31,'notes','',
 'expected_revision',(select updated_at from public.pond_water_reports where report_date=current_date-31)));
select pg_temp.assert_water((select notes='Less active today' from public.pond_water_reports where report_date=current_date-31),'Older clients preserve notes hidden from their edit form');
select public.update_daily_report_observation('water','af300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id',(select id from public.pond_water_reports where report_date=current_date-31),
 'report_date',current_date-31,'notes','','update_water_notes',true,
 'expected_revision',(select updated_at from public.pond_water_reports where report_date=current_date-31)));
select pg_temp.assert_water((select notes='' from public.pond_water_reports where report_date=current_date-31),'Farmer can clear the shrimp note');
-- Invalid optional values and missing core readings remain rejected.
do $$ declare key text; begin
 foreach key in array array['potassium','sodium','total_ammonia','un_ionised_ammonia','nitrites','bicarbonates'] loop
  begin
   perform public.update_daily_report_observation('water','af300000-0000-0000-0000-000000000001',jsonb_build_object(
    'id',(select id from public.pond_water_reports where report_date=current_date),
    'report_date',current_date,key,case when key='bicarbonates' then null else '-1' end,
    'expected_revision',(select updated_at from public.pond_water_reports where report_date=current_date)));
   raise exception 'FAILED: invalid value for %',key;
  exception when check_violation then null; end;
 end loop;
 begin
  perform public.update_daily_report_observation('water','af300000-0000-0000-0000-000000000001',jsonb_build_object(
   'id',(select id from public.pond_water_reports where report_date=current_date),'report_date',current_date,
   'notes','Stale change','expected_revision','2000-01-01T00:00:00Z'));
  raise exception 'FAILED: stale note edit';
 exception when sqlstate '40001' then null; end;
end $$;
select pg_temp.assert_water((select jsonb_array_length(public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000001')->'water_reports')=32),'Cycle history retains partial reports');
create temp table saved_water as select id,updated_at from public.pond_water_reports where report_date=current_date;
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.update_daily_report_observation('water','af300000-0000-0000-0000-000000000001',jsonb_build_object(
   'id',(select id from saved_water),'report_date',current_date,'notes','Foreign change','expected_revision',(select updated_at from saved_water)));
  raise exception 'FAILED: foreign note edit';
 exception when insufficient_privilege then null; end;
end $$;
select pg_temp.assert_water((select count(*)=0 from public.pond_water_reports),'Other owner cannot read partial reports');
reset role;
select pg_temp.assert_water(not has_function_privilege('anon','public.update_daily_report_observation(text,uuid,jsonb)','EXECUTE'),'Anonymous edits remain disabled');
rollback;
