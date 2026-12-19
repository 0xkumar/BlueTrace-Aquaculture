\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_edit(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %', label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ed100000-0000-0000-0000-000000000001','+919700019001','{"full_name":"Pond edit owner"}'),
 ('ed100000-0000-0000-0000-000000000002','+919700019002','{"full_name":"Other farm owner"}'),
 ('ed100000-0000-0000-0000-000000000003','+919700019003','{"full_name":"Pond manager"}');
insert into public.farms(id,name,owner_user_id) values
 ('ed200000-0000-0000-0000-000000000001','Pond edit farm','ed100000-0000-0000-0000-000000000001'),
 ('ed200000-0000-0000-0000-000000000002','Other farm','ed100000-0000-0000-0000-000000000002');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('ed200000-0000-0000-0000-000000000001','ed100000-0000-0000-0000-000000000003','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','ed300000-0000-0000-0000-000000000001','farm_id','ed200000-0000-0000-0000-000000000001',
 'name','Ready pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','ed300000-0000-0000-0000-000000000002','farm_id','ed200000-0000-0000-0000-000000000001',
 'name','Other pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select pg_temp.assert_edit(
 public.get_pond_edit_context('ed300000-0000-0000-0000-000000000001')->'cycle'='null'::jsonb
 and not (public.get_pond_edit_context('ed300000-0000-0000-0000-000000000001')->>'can_edit_stocking')::boolean,
 'never-stocked pond loads editable pond details without requiring a cycle');
select public.save_other_expense_inputs('ed300000-0000-0000-0000-000000000001',null,current_date-1,
 jsonb_build_array(jsonb_build_object('id','ed400000-0000-0000-0000-000000000001','type','Labour','amount',150)));
create temporary table preparation_before as select to_jsonb(e) as data from public.manual_expenses e
 where pond_id='ed300000-0000-0000-0000-000000000001';
create temporary table members_before as select to_jsonb(m) as data from public.farm_members m;
create temporary table cycles_before as select to_jsonb(c) as data from public.pond_crop_cycles c;
create temporary table seed_before as select to_jsonb(s) as data from public.pond_seed_stockings s;
select public.edit_pond_details('ed300000-0000-0000-0000-000000000001','Updated pond',1.5,'acre',6,'feet','North inlet');
select pg_temp.assert_edit((select name='Updated pond' and area=1.5 and depth=6 and location_text='North inlet'
 and stocking_date is null and purchased_pl=0 and bonus_pl=0 from public.ponds
 where id='ed300000-0000-0000-0000-000000000001'), 'pond edit persists without fabricating stocking');
select pg_temp.assert_edit(
 (select data from preparation_before)=(select to_jsonb(e) from public.manual_expenses e where pond_id='ed300000-0000-0000-0000-000000000001'),
 'preparation record and cost preserved exactly');
select pg_temp.assert_edit(
 not exists(select to_jsonb(c) from public.pond_crop_cycles c except select data from cycles_before)
 and not exists(select to_jsonb(s) from public.pond_seed_stockings s except select data from seed_before)
 and not exists(select to_jsonb(m) from public.farm_members m except select data from members_before),
 'cycle, stocking and team permissions unchanged');
do $$ begin
 begin
  perform public.edit_pond_details('ed300000-0000-0000-0000-000000000001','Other pond',1,'acre',5,'feet');
  raise exception 'FAILED: duplicate name accepted';
 exception when unique_violation then null; end;
 begin
  perform public.edit_pond_details('ed300000-0000-0000-0000-000000000001','',1,'acre',5,'feet');
  raise exception 'FAILED: blank name accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.edit_pond_details('ed300000-0000-0000-0000-000000000001','Invalid size',0,'acre',5,'feet');
  raise exception 'FAILED: zero size accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.edit_pond_details('ed300000-0000-0000-0000-000000000001','Invalid depth',1,'acre',0,'feet');
  raise exception 'FAILED: zero depth accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.assert_edit((select name='Updated pond' and area=1.5 and depth=6 from public.ponds
 where id='ed300000-0000-0000-0000-000000000001'), 'failed edits leave saved details unchanged');
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.get_pond_edit_context('ed300000-0000-0000-0000-000000000001');
  raise exception 'FAILED: other farmer loaded edit context';
 exception when insufficient_privilege then null; end;
 begin
  perform public.edit_pond_details('ed300000-0000-0000-0000-000000000001','Intruder',1,'acre',5,'feet');
  raise exception 'FAILED: other farmer edited pond';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin
  perform public.get_pond_edit_context('ed300000-0000-0000-0000-000000000001');
  raise exception 'FAILED: manager loaded owner edit context';
 exception when insufficient_privilege then null; end;
 begin
  perform public.edit_pond_details('ed300000-0000-0000-0000-000000000001','Manager edit',1,'acre',5,'feet');
  raise exception 'FAILED: manager edited owner pond';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
