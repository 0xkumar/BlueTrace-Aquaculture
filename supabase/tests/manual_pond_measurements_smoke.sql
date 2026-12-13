\set ON_ERROR_STOP on
begin;
create function pg_temp.check_pond(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('de100000-0000-0000-0000-000000000001','+919700000091','{"full_name":"Manual pond owner"}'),
 ('de100000-0000-0000-0000-000000000002','+919700000092','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('de200000-0000-0000-0000-000000000001','Manual pond farm','de100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','de100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','de300000-0000-0000-0000-000000000001',
 'farm_id','de200000-0000-0000-0000-000000000001','name','Manual acres',
 'species','VANNAMEI','area',0.349999,'area_unit','acre','depth',5,'depth_unit','feet'
),null,null);
select pg_temp.check_pond((select area=0.34 and area_unit='acre' and
 abs(area_square_meters-0.34*4046.8564224)<0.000001 and depth=5 and depth_meters=1.524
 and boundary_geojson is null and stocking_date is null and total_stocked_pl=0
 from public.ponds where id='de300000-0000-0000-0000-000000000001'), 'Acres truncate and feet convert without creating a crop');
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','de300000-0000-0000-0000-000000000002',
 'farm_id','de200000-0000-0000-0000-000000000001','name','Manual hectares',
 'species','VANNAMEI','area',0.65,'area_unit','hectare','depth',1.5,'depth_unit','meters'
),null,null);
select pg_temp.check_pond((select area=0.65 and area_square_meters=6500 and depth_meters=1.5
 from public.ponds where id='de300000-0000-0000-0000-000000000002'), 'Hectares and meters convert');
do $$ declare value jsonb; begin
 foreach value in array array[
  '{"area":0,"area_unit":"acre","depth":5,"depth_unit":"feet"}'::jsonb,
  '{"area":0.009,"area_unit":"acre","depth":5,"depth_unit":"feet"}'::jsonb,
  '{"area":1,"area_unit":"acre","depth":-1,"depth_unit":"feet"}'::jsonb,
  '{"area":1,"area_unit":"acre"}'::jsonb,
  '{"area":1,"area_unit":"bad","depth":5,"depth_unit":"feet"}'::jsonb,
  '{"area":1,"area_unit":"acre","depth":5,"depth_unit":"bad"}'::jsonb,
  '{"area":1,"area_unit":"acre","depth":101,"depth_unit":"meters"}'::jsonb
 ] loop
  begin
   perform public.create_pond_with_initial_costs(value || jsonb_build_object(
    'farm_id','de200000-0000-0000-0000-000000000001','name','Invalid','species','VANNAMEI'),null,null);
   raise exception 'FAILED: invalid measurement accepted: %',value;
  exception when sqlstate '22023' then null; end;
 end loop;
end $$;
select public.start_pond_cycle('de300000-0000-0000-0000-000000000001',
 'de400000-0000-0000-0000-000000000001',100000,current_date-25,
 date_trunc('month',current_date)::date,3,'Measured hatchery','VANNAMEI',0,false);
select public.shift_nursery_crop_with_measurements('de500000-0000-0000-0000-000000000001',
 'de300000-0000-0000-0000-000000000001','de300000-0000-0000-0000-000000000002',
 10000,current_date,25,2.5,'g') as shifted_destination \gset
select pg_temp.check_pond((select area=0.65 and area_unit='hectare' and area_square_meters=6500
 and depth_meters=1.5 and check_tray_count=3 and total_stocked_pl=10000
 from public.ponds where id=:'shifted_destination'::uuid), 'Nursery destination keeps manual dimensions and receives source tray count');
select pg_temp.check_pond(public.shift_nursery_crop_with_measurements('de500000-0000-0000-0000-000000000001',
 'de300000-0000-0000-0000-000000000001','de300000-0000-0000-0000-000000000002',
 10000,current_date,25,2.5,'g')=:'shifted_destination'::uuid, 'Nursery retry returns same crop');
select set_config('request.jwt.claim.sub','de100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.create_pond_with_initial_costs(jsonb_build_object(
   'farm_id','de200000-0000-0000-0000-000000000001','name','Foreign pond',
   'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
  raise exception 'FAILED: another owner created pond';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
