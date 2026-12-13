\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';

-- Prepare a real legacy comparison before retiring its capture trigger.
insert into auth.users(id,phone,raw_user_meta_data) values
 ('eb100000-0000-0000-0000-000000000001','+919700008201','{"full_name":"Growth retirement owner"}'),
 ('eb100000-0000-0000-0000-000000000002','+919700008202','{"full_name":"Other growth owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('eb200000-0000-0000-0000-000000000001','Growth retirement farm',
  'eb100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.feed_products(id,brand,product_name) values
 ('eb500000-0000-0000-0000-000000000001','Growth retirement','Feed');
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin) values
 ('eb500000-0000-0000-0000-000000000001',50,current_date-100,
  'eb100000-0000-0000-0000-000000000001');

select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare d integer; pid uuid; begin
  foreach d in array array[20,45] loop
    pid:=('eb300000-0000-0000-0000-'||lpad(d::text,12,'0'))::uuid;
    perform public.create_pond_with_initial_costs(jsonb_build_object(
      'id',pid,'farm_id','eb200000-0000-0000-0000-000000000001',
      'name','Growth retirement '||d,'species','VANNAMEI','check_tray_count',3,
      'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
    ),null,null);
    perform public.create_pond_cycle(pid,gen_random_uuid(),100000,current_date-d,
      date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0);
  end loop;
end $$;
select public.record_feed('eb300000-0000-0000-0000-000000000045',current_date-1,1,
  'eb500000-0000-0000-0000-000000000001',48.6);
insert into public.count_samples(id,pond_id,sample_date,count_value,entered_by) values
 ('eb600000-0000-0000-0000-000000000001','eb300000-0000-0000-0000-000000000045',
  current_date-1,50,auth.uid());
reset role;

create schema growth_retirement_test;
create table growth_retirement_test.expected as
select to_jsonb(o) as archived_observation,
  (select count(*) from public.pond_growth_observations) as observation_count,
  (select count(*) from public.growth_benchmarks) as benchmark_count,
  (select count(*) from public.growth_benchmark_days) as benchmark_day_count
from public.pond_growth_observations o
where pond_id='eb300000-0000-0000-0000-000000000045'
  and observation_date=current_date-1;
do $$ begin
  if (select count(*) from growth_retirement_test.expected)<>1 then
    raise exception 'Legacy growth comparison fixture was not captured';
  end if;
end $$;
grant usage on schema growth_retirement_test to authenticated;
grant select on growth_retirement_test.expected to authenticated;
commit;
