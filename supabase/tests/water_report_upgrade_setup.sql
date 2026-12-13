-- An existing nitrate reading must survive the nitrite schema change.
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ae100000-0000-0000-0000-000000000001','919022000001','{"full_name":"Water upgrade owner"}');
insert into public.farms(id,owner_user_id,name) values
 ('ae200000-0000-0000-0000-000000000001','ae100000-0000-0000-0000-000000000001','Old water farm');
select set_config('request.jwt.claim.sub','ae100000-0000-0000-0000-000000000001',false);
insert into public.ponds(id,farm_id,name,species,stocking_date,purchased_pl,created_by,boundary_geojson) values
 ('ae400000-0000-0000-0000-000000000001','ae200000-0000-0000-0000-000000000001',
  'Old water pond','VANNAMEI',current_date-5,10000,
  'ae100000-0000-0000-0000-000000000001',
  '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}');
insert into public.pond_water_reports(pond_id,report_date,ph,salinity,total_alkalinity,
 bicarbonates,calcium,magnesium,total_hardness,potassium,sodium,total_ammonia,nitrates,entered_by)
 values('ae400000-0000-0000-0000-000000000001',current_date,8,15,120,
 140,360,1000,1300,180,220,0.1,2.5,'ae100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','',false);
