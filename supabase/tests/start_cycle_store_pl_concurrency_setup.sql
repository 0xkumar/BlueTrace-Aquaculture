\set ON_ERROR_STOP on
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ac100000-0000-0000-0000-000000000001','+919700000281','{"full_name":"Concurrent cycle owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ac200000-0000-0000-0000-000000000001','Concurrent cycle farm','ac100000-0000-0000-0000-000000000001'),
 ('ac200000-0000-0000-0000-000000000002','Cycle/manual removal farm','ac100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ac100000-0000-0000-0000-000000000001',false);
set role authenticated;
do $$ declare n integer; begin
 for n in 1..3 loop
  perform public.create_pond_with_initial_costs(jsonb_build_object(
   'id','ac300000-0000-0000-0000-'||lpad(n::text,12,'0'),
   'farm_id',case when n=3 then 'ac200000-0000-0000-0000-000000000002' else 'ac200000-0000-0000-0000-000000000001' end,
   'name','Concurrent Start Pond '||n,'species','VANNAMEI','boundary_geojson',
   '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
 end loop;
end $$;
select public.save_store_pl_record('ac500000-0000-0000-0000-000000000001',
 'ac200000-0000-0000-0000-000000000001',current_date,false,100,20,0.1,10,0);
select public.save_store_pl_record('ac500000-0000-0000-0000-000000000002',
 'ac200000-0000-0000-0000-000000000002',current_date,false,100,20,0.1,10,0);
