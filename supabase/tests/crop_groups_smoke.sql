\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_crops(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ec100000-0000-0000-0000-000000000001','+919811111111','{"full_name":"Crop owner"}'),
 ('ec100000-0000-0000-0000-000000000002','+919811111112','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ec200000-0000-0000-0000-000000000001','Crop farm','ec100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ec100000-0000-0000-0000-000000000001',true);
insert into public.ponds(id,farm_id,name,species,area,area_unit,depth,depth_unit,created_by) values
 ('ec300000-0000-0000-0000-000000000001','ec200000-0000-0000-0000-000000000001','Crop pond','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('ec300000-0000-0000-0000-000000000002','ec200000-0000-0000-0000-000000000001','Store pond','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('ec300000-0000-0000-0000-000000000003','ec200000-0000-0000-0000-000000000001','Shifted pond','VANNAMEI',1,'acre',4,'feet',auth.uid()),
 ('ec300000-0000-0000-0000-000000000004','ec200000-0000-0000-0000-000000000001','Chained shift pond','VANNAMEI',1,'acre',4,'feet',auth.uid());
set local role authenticated;
select public.start_pond_crop('ec300000-0000-0000-0000-000000000001','ec400000-0000-0000-0000-000000000001',100,
 current_date-2,date_trunc('month',current_date-2)::date,4,'Hatchery','VANNAMEI',0,false,E' Summer\tCrop 2026 ');
select public.start_pond_crop('ec300000-0000-0000-0000-000000000001','ec400000-0000-0000-0000-000000000001',100,
 current_date-2,date_trunc('month',current_date-2)::date,4,'Hatchery','VANNAMEI',0,false,'Summer Crop 2026');
select pg_temp.check_crops((select crop_name='Summer Crop 2026' from public.pond_crop_cycles
 where id='ec400000-0000-0000-0000-000000000001'),'Normalized crop label is saved and exact retry works');
select pg_temp.check_crops(public.get_pond_cycles('ec300000-0000-0000-0000-000000000001')->0->>'crop_name'='Summer Crop 2026',
 'Cycle browser returns the saved crop label');
select pg_temp.check_crops(public.get_pond_cycle_history('ec300000-0000-0000-0000-000000000001',
 'ec400000-0000-0000-0000-000000000001')->'cycle'->>'crop_name'='Summer Crop 2026','Archived cycle includes crop label');
do $$ declare label text; begin
 foreach label in array array[null::text,'','  ','Enter Manually','__manual_crop__',repeat('x',121)] loop
  begin
   perform public.start_pond_crop('ec300000-0000-0000-0000-000000000002',gen_random_uuid(),100,
    current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',null,false,label);
   raise exception 'FAILED: Invalid crop name accepted';
  exception when sqlstate '22023' then null; end;
 end loop;
 begin
  perform public.start_pond_crop('ec300000-0000-0000-0000-000000000001','ec400000-0000-0000-0000-000000000001',100,
   current_date-2,date_trunc('month',current_date-2)::date,4,'Hatchery','VANNAMEI',0,false,'Winter Crop 2026');
  raise exception 'FAILED: Changed crop retry accepted';
 exception when sqlstate '22023' then null; end;
end $$;

select public.save_store_pl_record('ec500000-0000-0000-0000-000000000001',
 'ec200000-0000-0000-0000-000000000001',current_date,false,100,0,1,100,0);
reset role;
create function pg_temp.reject_crop_label() returns trigger language plpgsql as $$
begin if new.crop_name='Reject crop' then raise exception 'Test label persistence failure' using errcode='22023'; end if; return new; end $$;
create trigger reject_crop_label before update of crop_name on public.pond_crop_cycles
 for each row execute function pg_temp.reject_crop_label();
set local role authenticated;
do $$ begin
 begin
  perform public.start_pond_crop('ec300000-0000-0000-0000-000000000002','ec400000-0000-0000-0000-000000000099',50,
   current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',null,true,'Reject crop');
  raise exception 'FAILED: Crop label failure did not fire';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_crops((public.get_store_pl_balance('ec200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=100,
 'Crop label failure rolls back Store allocation');
select pg_temp.check_crops(not exists(select 1 from public.pond_crop_cycles where id='ec400000-0000-0000-0000-000000000099'),
 'Crop label failure rolls back cycle');
select public.start_pond_crop('ec300000-0000-0000-0000-000000000002','ec400000-0000-0000-0000-000000000002',50,
 current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',null,true,'My Manual Crop');
select public.start_pond_crop('ec300000-0000-0000-0000-000000000002','ec400000-0000-0000-0000-000000000002',50,
 current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',null,true,'My Manual Crop');
select pg_temp.check_crops((public.get_store_pl_balance('ec200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=50,
 'Named crop retry debits Store only once');

reset role;
update public.pond_crop_cycles set closed_at=now()-interval '1 day' where id='ec400000-0000-0000-0000-000000000001';
update public.ponds set status='CLOSED',closed_at=now()-interval '1 day' where id='ec300000-0000-0000-0000-000000000001';
set local role authenticated;
select public.start_pond_crop('ec300000-0000-0000-0000-000000000001','ec400000-0000-0000-0000-000000000003',100,
 current_date,date_trunc('month',current_date)::date,4,'Hatchery','VANNAMEI',null,false,'Winter Crop 2026');
select public.start_pond_crop('ec300000-0000-0000-0000-000000000001','ec400000-0000-0000-0000-000000000001',100,
 current_date-2,date_trunc('month',current_date-2)::date,4,'Hatchery','VANNAMEI',0,false,'Summer Crop 2026');
select pg_temp.check_crops((select count(*)=2 from public.pond_crop_cycles
 where pond_id='ec300000-0000-0000-0000-000000000001' and crop_name in ('Summer Crop 2026','Winter Crop 2026')),
 'Later crops and old retries preserve both labels');

select public.shift_nursery_crop_with_measurements('ec600000-0000-0000-0000-000000000001',
 'ec300000-0000-0000-0000-000000000001','ec300000-0000-0000-0000-000000000003',10,current_date,0.1,10,'g') as crop_shift_destination \gset
select pg_temp.check_crops((select c.crop_name='Winter Crop 2026' from public.pond_nursery_transfers t
 join public.pond_crop_cycles c on c.id=t.destination_crop_id where t.id='ec600000-0000-0000-0000-000000000001'),
 'Shifted cycle inherits the source crop label');
select public.shift_nursery_crop_with_measurements('ec600000-0000-0000-0000-000000000001',
 'ec300000-0000-0000-0000-000000000001','ec300000-0000-0000-0000-000000000003',10,current_date,0.1,10,'g');
select public.shift_nursery_crop_with_measurements('ec600000-0000-0000-0000-000000000002',
 :'crop_shift_destination'::uuid,'ec300000-0000-0000-0000-000000000004',5,current_date,0.05,10,'g');
select pg_temp.check_crops((select c.crop_name='Winter Crop 2026' from public.pond_nursery_transfers t
 join public.pond_crop_cycles c on c.id=t.destination_crop_id where t.id='ec600000-0000-0000-0000-000000000002'),
 'Chained shifts retain the same crop label');

select set_config('request.jwt.claim.sub','ec100000-0000-0000-0000-000000000002',true);
select pg_temp.check_crops(not exists(select 1 from public.pond_crop_cycles where pond_id='ec300000-0000-0000-0000-000000000001'),
 'Crop groups remain protected by pond access');
do $$ begin
 begin
  perform public.start_pond_crop('ec300000-0000-0000-0000-000000000001','ec400000-0000-0000-0000-000000000001',100,
   current_date-2,date_trunc('month',current_date-2)::date,4,'Hatchery','VANNAMEI',0,false,'Summer Crop 2026');
  raise exception 'FAILED: Other account retried owner crop';
 exception when sqlstate '42501' then null; end;
end $$;
rollback;
