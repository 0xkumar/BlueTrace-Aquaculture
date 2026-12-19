\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_identity(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
create function pg_temp.identity_pond(label text, farm uuid default 'ef020000-0000-0000-0000-000000000001')
returns uuid language plpgsql as $$
begin return public.create_pond_with_initial_costs(jsonb_build_object(
  'farm_id',farm,'name',label,'species','VANNAMEI',
  'area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null); end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('ef010000-0000-0000-0000-000000000001','+919700099971','{"full_name":"Identity test owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ef020000-0000-0000-0000-000000000001','Identity farm','ef010000-0000-0000-0000-000000000001'),
 ('ef020000-0000-0000-0000-000000000002','Other identity farm','ef010000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ef010000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.identity_pond('Pond Number 6') original \gset
select gen_random_uuid() first_crop \gset
select public.start_pond_cycle(:'original',:'first_crop',100000,current_date-20,
 date_trunc('month',current_date)::date,3,'Identity hatchery','VANNAMEI',0,false);

-- Simulate a crop closed four days ago without changing any live data.
reset role;
update public.pond_crop_cycles set closed_at=(current_date-4)::timestamptz where id=:'first_crop';
update public.ponds set status='CLOSED',closed_at=(current_date-4)::timestamptz where id=:'original';
set local role authenticated;
select set_config('identity.original',:'original',true);
do $$ declare label text; constraint_name text; begin
 foreach label in array array['Pond Number 6',' pond number 6 ','POND NUMBER 6'] loop
  begin
   perform pg_temp.identity_pond(label);
   raise exception 'FAILED: duplicate closed pond name was accepted';
  exception when unique_violation then
   get stacked diagnostics constraint_name=CONSTRAINT_NAME;
   if constraint_name<>'ponds_persistent_farm_name_key' then raise; end if;
  end;
 end loop;
end $$;
select pg_temp.identity_pond('Other pond') other \gset
select set_config('identity.other',:'other',true);
do $$ begin
 begin
  perform public.edit_pond_details(current_setting('identity.other')::uuid,'pond number 6',1,'acre',5,'feet');
  raise exception 'FAILED: rename claimed a closed physical pond name';
 exception when unique_violation then null; end;
 begin
  insert into public.ponds(farm_id,name,species,status,created_by,area,area_unit,depth,depth_unit)
   values('ef020000-0000-0000-0000-000000000001','Pond Number 6','VANNAMEI','CLOSED',auth.uid(),1,'acre',5,'feet');
  raise exception 'FAILED: closed duplicate insert was accepted';
 exception when unique_violation then null; end;
end $$;
select pg_temp.identity_pond('Pond Number 6','ef020000-0000-0000-0000-000000000002') other_farm_pond \gset
select pg_temp.check_identity(:'other_farm_pond'::uuid<>:'original'::uuid,'Same name in another farm remains allowed');
select public.edit_pond_details(:'original','Pond Number 6',1,'acre',5,'feet','Updated pond location');
select gen_random_uuid() next_crop \gset
select public.start_pond_cycle(:'original',:'next_crop',200000,current_date-2,
 date_trunc('month',current_date)::date,3,'Identity hatchery','VANNAMEI',0,false);
select public.start_pond_cycle(:'original',:'next_crop',200000,current_date-2,
 date_trunc('month',current_date)::date,3,'Identity hatchery','VANNAMEI',0,false);
select pg_temp.check_identity((select count(*)=2 from public.pond_crop_cycles where pond_id=:'original')
 and (select count(*)=1 from public.ponds where farm_id='ef020000-0000-0000-0000-000000000001'
 and lower(btrim(name))='pond number 6'),'Start Cycle and retry reuse the original pond; old crop stays linked');
select pg_temp.check_identity((select closed_at=(current_date-4)::timestamptz and stocking_date=current_date-20
 from public.pond_crop_cycles where id=:'first_crop'),'Restart preserves the closed crop dates');

-- Reuse a closed physical destination with an actual historical crop.
select pg_temp.identity_pond('Nursery source') source \gset
select pg_temp.identity_pond('Nursery destination') destination \gset
select gen_random_uuid() source_crop,gen_random_uuid() destination_old_crop \gset
select public.start_pond_cycle(:'source',:'source_crop',500000,current_date-20,
 date_trunc('month',current_date)::date,3,'Identity hatchery','VANNAMEI',0,false);
select public.start_pond_cycle(:'destination',:'destination_old_crop',100000,current_date-50,
 date_trunc('month',current_date)::date,3,'Old hatchery','VANNAMEI',0,false);
reset role;
update public.pond_crop_cycles set closed_at=(current_date-5)::timestamptz where id=:'destination_old_crop';
update public.ponds set status='CLOSED',closed_at=(current_date-5)::timestamptz where id=:'destination';
set local role authenticated;
select count(*) pond_count_before from public.ponds \gset
select gen_random_uuid() shift_request \gset
select public.shift_nursery_crop_with_measurements(:'shift_request',:'source',:'destination',10000,current_date,25,2.5,'g') received \gset
select public.shift_nursery_crop_with_measurements(:'shift_request',:'source',:'destination',10000,current_date,25,2.5,'g') retried \gset
select pg_temp.check_identity(:'received'::uuid=:'destination'::uuid and :'retried'::uuid=:'destination'::uuid
 and (select count(*) from public.ponds)=:'pond_count_before'::int,'Nursery shift and retry never clone the selected pond');
select pg_temp.check_identity((select count(*)=2 from public.pond_crop_cycles where pond_id=:'destination')
 and (select closed_at=(current_date-5)::timestamptz from public.pond_crop_cycles where id=:'destination_old_crop'),
 'Receiving cycle and closed history stay under one physical pond');
select pg_temp.check_identity((select destination_pond_id=previous_destination_pond_id
 from public.pond_nursery_transfers where id=:'shift_request'),'Saved transfer provenance retains the selected destination ID');
select pg_temp.check_identity(not has_function_privilege('anon','public.prevent_duplicate_pond_identity()','execute')
 and not has_function_privilege('authenticated','public.prevent_duplicate_pond_identity()','execute'),
 'Internal identity guard is callable only through database triggers');
rollback;
