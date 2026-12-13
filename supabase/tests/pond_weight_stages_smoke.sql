\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';
create function pg_temp.assert_weight_stages(value boolean,label text) returns void
language plpgsql as $$ begin
  if value is distinct from true then raise exception 'FAILED: %',label; end if;
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('ed100000-0000-0000-0000-000000000001','+919700009101','{"full_name":"Weight stages owner"}'),
 ('ed100000-0000-0000-0000-000000000002','+919700009102','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('ed200000-0000-0000-0000-000000000001','Weight stages farm','ed100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.feed_products(id,brand,product_name) values
 ('ed500000-0000-0000-0000-000000000001','Weight stages','Feed');
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin) values
 ('ed500000-0000-0000-0000-000000000001',50,current_date-100,'ed100000-0000-0000-0000-000000000001');
insert into public.reference_shrimp_prices(species,count_value,price_per_kg,price_date,created_by)
 values('VANNAMEI',50,200,current_date,'ed100000-0000-0000-0000-000000000001');

create function pg_temp.stage_pond(pond_id uuid,doc integer,opening numeric default 0)
returns uuid language plpgsql as $$ begin
  perform public.create_pond_with_initial_costs(jsonb_build_object(
    'id',pond_id,'farm_id','ed200000-0000-0000-0000-000000000001',
    'name','Pond '||right(pond_id::text,4),'species','VANNAMEI','check_tray_count',3,
    'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
  ),null,null);
  return public.create_pond_cycle(pond_id,gen_random_uuid(),100000,current_date-doc,
    date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',opening);
end $$;

select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
set local role authenticated;

-- DOC boundaries: the weight remains density-based throughout DOC30, even
-- when a count was entered, and DOC46 cannot fall back to modeled growth.
do $$ declare d integer; pid uuid; m record; w numeric; expected_b numeric; begin
  foreach d in array array[25,26,30,31,44,45,46] loop
    pid:=('ed300000-0000-0000-0000-'||lpad(d::text,12,'0'))::uuid;
    perform pg_temp.stage_pond(pid,d);
    perform public.record_feed(pid,current_date-1,1,'ed500000-0000-0000-0000-000000000001',30);
    if d in (25,30) then
      insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
        values(pid,current_date,50,auth.uid());
    end if;
    select * into m from public.get_pond_operational_metrics(pid);
    select public.pond_insights_weight((95000/area_square_meters)::numeric,d)
      into w from public.ponds where id=pid;
    if d=46 then
      perform pg_temp.assert_weight_stages(m.estimated_biomass_kg is null and
        m.calculation_payload_json->>'average_body_weight_g' is null and
        m.calculation_payload_json->>'waiting_for'='COUNT','DOC46 requires count');
    else
      expected_b:=case when d=25 then 95000*w/1000
                       else 30/(public.pond_insights_feed_percent(w)/100) end;
      perform pg_temp.assert_weight_stages(
        abs((m.calculation_payload_json->>'average_body_weight_g')::numeric-w)<0.00000001 and
        m.estimated_biomass_kg=round(expected_b,3) and
        m.calculation_payload_json->>'method'=case when d=25 then 'DENSITY_DOC' else 'DENSITY_FEED' end,
        'Correct weight and biomass method at DOC'||d);
      if d=25 then
        perform pg_temp.assert_weight_stages(m.estimated_survival_percent=95,'DOC25 assumes95%');
      else
        perform pg_temp.assert_weight_stages(m.estimated_survival_percent<>95,
          'DOC'||d||' survival follows feed instead of fixed95%');
      end if;
    end if;
    if d in (31,44,45,46) then
      insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
        values(pid,current_date,50,auth.uid());
      select * into m from public.get_pond_operational_metrics(pid);
      perform pg_temp.assert_weight_stages(m.estimated_biomass_kg=round(30/(2.43/100),3) and
        (m.calculation_payload_json->>'average_body_weight_g')::numeric=20 and
        m.calculation_payload_json->>'method'='YESTERDAY_FEED',
        'Supplied count drives weight and feed biomass at DOC'||d);
    end if;
  end loop;
end $$;

-- Missing yesterday feed keeps a real count's weight and sample date,
-- without manufacturing biomass or a new biological calculation basis.
select pg_temp.stage_pond('ed300000-0000-0000-0000-000000000146',46);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('ed300000-0000-0000-0000-000000000146',current_date-2,80,auth.uid());
select pg_temp.assert_weight_stages((select estimated_biomass_kg is null and
  (calculation_payload_json->>'average_body_weight_g')::numeric=12.5 and
  (calculation_payload_json->>'count_sample_date')::date=current_date-2 and
  calculation_payload_json->>'method'='YESTERDAY_FEED'
  from public.get_pond_operational_metrics('ed300000-0000-0000-0000-000000000146')),
  'DOC46 count weight remains available independently of feed');

-- A valid stale count retains its saved basis rather than replacing it with
-- today's date. Existing count/stock matching and frozen-FCR rules remain.
select pg_temp.stage_pond('ed300000-0000-0000-0000-000000000160',60,1000);
select public.record_feed('ed300000-0000-0000-0000-000000000160',current_date-7,1,
 'ed500000-0000-0000-0000-000000000001',24.3);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('ed300000-0000-0000-0000-000000000160',current_date-6,50,auth.uid());
select pg_temp.assert_weight_stages((select
  estimated_biomass_kg=1000 and
  (calculation_payload_json->>'average_body_weight_g')::numeric=20 and
  (calculation_payload_json->>'basis_date')::date=current_date-6 and
  (calculation_payload_json->>'fcr_frozen')::boolean
  from public.get_pond_operational_metrics('ed300000-0000-0000-0000-000000000160')),
  'Late stale count keeps its historical estimate date and frozen FCR');

-- Only authorized public RPCs are callable. The implementation helpers stay
-- private, and another farmer cannot inspect the new boundary pond's data.
select pg_temp.assert_weight_stages(
 not has_function_privilege('authenticated','public.refresh_feed_derived_biomass(uuid)','EXECUTE') and
 not has_function_privilege('authenticated','public.pond_insights_selected_snapshot(uuid)','EXECUTE'),
 'Private helper access is preserved');
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000002',true);
do $$ begin
  begin
    perform * from public.get_pond_operational_metrics('ed300000-0000-0000-0000-000000000045');
    raise exception 'Foreign pond became readable after weight-stage update';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
