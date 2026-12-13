\set ON_ERROR_STOP on
begin;
set local timezone to 'UTC';

create function pg_temp.assert_true(value boolean, label text)
returns void language plpgsql as $$
begin
  if value is distinct from true then raise exception 'FAILED: %', label; end if;
end $$;

-- Require the expected failure reason so another failing constraint cannot
-- accidentally make a bad input or access-control check appear successful.
create function pg_temp.denied(statement text, expected_state text, label text)
returns void language plpgsql security invoker as $$
begin
  begin
    execute statement;
  exception when others then
    if sqlstate = expected_state then return; end if;
    raise exception 'FAILED: %: expected SQLSTATE %, got % (%)',
      label, expected_state, sqlstate, sqlerrm;
  end;
  raise exception 'FAILED: %: statement was unexpectedly allowed', label;
end $$;

-- This helper supplies a valid existing water panel. Each test changes only
-- smart context columns, preserving the production insert triggers and RLS.
create function pg_temp.insert_context(extra_columns text default '', extra_values text default '')
returns uuid language plpgsql security invoker as $$
declare result_id uuid;
begin
  execute
    'insert into public.pond_water_reports('
    || 'pond_id,report_date,ph,dissolved_oxygen,salinity,temperature,'
    || 'total_alkalinity,bicarbonates,calcium,magnesium,total_hardness,'
    || 'potassium,sodium,total_ammonia,ionised_ammonia,un_ionised_ammonia,'
    || 'nitrites,water_depth_feet,entered_by'
    || case when extra_columns = '' then '' else ',' || extra_columns end
    || ') values ('
    || '''bc400000-0000-0000-0000-000000000001'',current_date,7.8,5.2,2,29,'
    || '120,146.4,40,78,420,22,608.7,0.1234,0.1200,0.0034,0.2345,5,auth.uid()'
    || case when extra_values = '' then '' else ',' || extra_values end
    || ') returning id'
    into result_id;
  return result_id;
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('bc100000-0000-0000-0000-000000000001','+919803000001','{"full_name":"Smart water owner"}'),
 ('bc100000-0000-0000-0000-000000000002','+919803000002','{"full_name":"Other water owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('bc200000-0000-0000-0000-000000000001','Smart water farm',
  'bc100000-0000-0000-0000-000000000001','UTC');
select set_config('request.jwt.claim.sub','bc100000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.ponds(
 id,farm_id,name,species,purchased_pl,created_by,boundary_geojson,
 check_tray_count,planned_total_seed,planned_stocking_date,hatchery_name)
values (
 'bc400000-0000-0000-0000-000000000001','bc200000-0000-0000-0000-000000000001',
 'Smart water pond','VANNAMEI',0,auth.uid(),
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}',
 4,12000,current_date-4,'Water Test Hatchery');
select public.start_quick_cycle('bc400000-0000-0000-0000-000000000001');

select pg_temp.insert_context();
select pg_temp.assert_true(
 (select ammonia_basis='unknown' and nitrite_basis='unknown'
   and chloride is null and ph_morning is null and ph_evening is null
   and shrimp_distress=false and days_of_culture=5
  from public.pond_water_reports
  where pond_id='bc400000-0000-0000-0000-000000000001'),
 'Omitted context defaults to unknown basis and unmeasured optional values');

select pg_temp.insert_context(
 'ammonia_basis,nitrite_basis,chloride,ph_morning,ph_evening,shrimp_distress,notes',
 '''nitrogen'',''nitrogen'',1100.125,7.15,8.45,true,''Nitrogen panel''');
select pg_temp.assert_true(
 (select ammonia_basis='nitrogen' and nitrite_basis='nitrogen'
   and total_ammonia=0.1234 and ionised_ammonia=0.1200
   and un_ionised_ammonia=0.0034 and nitrites=0.2345
   and chloride=1100.125 and ph_morning=7.15 and ph_evening=8.45
   and shrimp_distress=true and salinity=2
  from public.pond_water_reports where notes='Nitrogen panel'),
 'Nitrogen bases and context measurements retain their values without conversion');

select pg_temp.insert_context(
 'ammonia_basis,nitrite_basis,chloride,ph_morning,ph_evening,shrimp_distress,notes',
 '''compound'',''ion'',null,null,null,false,''Compound panel''');
select pg_temp.assert_true(
 (select ammonia_basis='compound' and nitrite_basis='ion'
   and total_ammonia=0.1234 and ionised_ammonia=0.1200
   and un_ionised_ammonia=0.0034 and nitrites=0.2345
   and chloride is null and ph_morning is null and ph_evening is null
   and shrimp_distress=false
  from public.pond_water_reports where notes='Compound panel'),
 'Compound and ion bases preserve raw measurements and accept optional null context');

select pg_temp.insert_context(
 'ammonia_basis,nitrite_basis,chloride,ph_morning,ph_evening,notes',
 '''unknown'',''unknown'',0,0,14,''Lower boundary panel''');
select pg_temp.insert_context(
 'chloride,ph_morning,ph_evening,notes',
 '100000,14,0,''Upper boundary panel''');
select pg_temp.assert_true(
 (select count(*)=2 from public.pond_water_reports
  where notes in ('Lower boundary panel','Upper boundary panel')
    and chloride in (0,100000) and ph_morning in (0,14) and ph_evening in (0,14)),
 'Zero results and accepted upper boundaries are preserved as measured values');

-- Optional numeric fields must accept missing context while rejecting special
-- numeric values and impossible ranges at the database boundary.
do $$
declare field_name text; bad_value text;
begin
  foreach field_name in array array['chloride','ph_morning','ph_evening'] loop
    foreach bad_value in array array['NaN','Infinity','-Infinity','-0.01'] loop
      perform pg_temp.denied(
        format('select pg_temp.insert_context(%L,%L)',field_name,quote_literal(bad_value)),
        '23514',field_name || ' rejects ' || bad_value);
    end loop;
  end loop;
  perform pg_temp.denied(
    'select pg_temp.insert_context(''chloride'',''100000.01'')',
    '23514','Chloride rejects its upper range overflow');
end $$;
select pg_temp.denied(
 $$select pg_temp.insert_context('ph_morning','14.01')$$,
 '23514','Morning pH rejects its upper range overflow');
select pg_temp.denied(
 $$select pg_temp.insert_context('ph_evening','14.01')$$,
 '23514','Evening pH rejects its upper range overflow');
select pg_temp.denied(
 $$select pg_temp.insert_context('ammonia_basis','''TAN''')$$,
 '23514','Unrecognized ammonia basis is rejected');
select pg_temp.denied(
 $$select pg_temp.insert_context('nitrite_basis','''compound''')$$,
 '23514','Unrecognized nitrite basis is rejected');
select pg_temp.denied(
 $$select pg_temp.insert_context('ammonia_basis','null')$$,
 '23502','Missing ammonia basis must use unknown instead of null');
select pg_temp.denied(
 $$select pg_temp.insert_context('nitrite_basis','null')$$,
 '23502','Missing nitrite basis must use unknown instead of null');
select pg_temp.denied(
 $$select pg_temp.insert_context('shrimp_distress','null')$$,
 '23502','Distress flag cannot be null');
select pg_temp.denied(
 $$select pg_temp.insert_context('shrimp_distress','''invalid''')$$,
 '22P02','Distress accepts only boolean-compatible values');
select pg_temp.assert_true(
 (select count(*)=5 from public.pond_water_reports
  where pond_id='bc400000-0000-0000-0000-000000000001'),
 'All rejected context writes leave the five valid panels unchanged');

-- Adding columns must not expand the existing report access permissions.
reset role;
select set_config('request.jwt.claim.sub','bc100000-0000-0000-0000-000000000002',true);
set local role authenticated;
select pg_temp.assert_true(
 (select count(*)=0 from public.pond_water_reports
  where pond_id='bc400000-0000-0000-0000-000000000001'),
 'Another farmer cannot read reports or their new context');
select pg_temp.denied(
 $$select pg_temp.insert_context('ammonia_basis,nitrite_basis,chloride,shrimp_distress',
   '''nitrogen'',''nitrogen'',1100,true')$$,
 '42501','Another farmer cannot insert new context into the owner pond');
select pg_temp.denied(
 $$update public.pond_water_reports set ammonia_basis='compound',chloride=0
   where pond_id='bc400000-0000-0000-0000-000000000001'$$,
 '42501','Another farmer cannot alter stored context');
select pg_temp.denied(
 $$delete from public.pond_water_reports
   where pond_id='bc400000-0000-0000-0000-000000000001'$$,
 '42501','Another farmer cannot delete reports');

reset role;
select set_config('request.jwt.claim.sub','',true);
set local role anon;
select pg_temp.denied(
 $$select ammonia_basis,chloride,shrimp_distress from public.pond_water_reports$$,
 '42501','Anonymous users cannot read report context');
reset role;
select set_config('request.jwt.claim.sub','bc100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.assert_true(
 (select count(*)=5 and count(*) filter (where shrimp_distress)=1
  from public.pond_water_reports
  where pond_id='bc400000-0000-0000-0000-000000000001'),
 'Owner retains all valid context after denied cross-owner access');
select pg_temp.assert_true(
 (select total_ammonia=0.1234 and ammonia_basis='nitrogen' and chloride=1100.125
  from public.pond_water_reports where notes='Nitrogen panel'),
 'Denied changes cannot rewrite the owner measurement or basis');
rollback;
\echo 'Smart water context database checks passed.'
