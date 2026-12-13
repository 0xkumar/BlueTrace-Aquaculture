\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_start(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ab100000-0000-0000-0000-000000000001','+919700000291','{"full_name":"Start Cycle owner"}'),
 ('ab100000-0000-0000-0000-000000000002','+919700000292','{"full_name":"Other Cycle owner"}'),
 ('ab100000-0000-0000-0000-000000000003','+919700000293','{"full_name":"Cycle manager"}');
insert into public.farms(id,name,owner_user_id) values
 ('ab200000-0000-0000-0000-000000000001','Start Cycle farm','ab100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('ab200000-0000-0000-0000-000000000001','ab100000-0000-0000-0000-000000000003','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','ab100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare n integer; begin
 for n in 1..8 loop
  perform public.create_pond_with_initial_costs(jsonb_build_object(
   'id','ab300000-0000-0000-0000-'||lpad(n::text,12,'0'),
   'farm_id','ab200000-0000-0000-0000-000000000001','name','Start Pond '||n,
   'species','VANNAMEI','boundary_geojson',
   '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
 end loop;
end $$;
-- Outside PL do not require a Store balance. DOC 1 omits previous feed.
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000001',
 'ab400000-0000-0000-0000-000000000001',25,current_date-1,date_trunc('month',current_date)::date,
 10,'Outside hatchery','VANNAMEI',null,false);
select pg_temp.check_start((select not from_store and previous_feed_kg is null and check_tray_count=10
 from public.pond_crop_cycles where id='ab400000-0000-0000-0000-000000000001'),'Outside source and DOC 1 saved without feed');
select pg_temp.check_start((select purchased_pl=25 and bonus_pl=0 from public.ponds
 where id='ab300000-0000-0000-0000-000000000001'),'Outside combined total is stocked once');
select pg_temp.check_start((select count(id)=0 from public.store_pl_records),'Outside source creates no PL Store entry');
select public.save_store_pl_record('ab500000-0000-0000-0000-000000000001',
 'ab200000-0000-0000-0000-000000000001',current_date-3,false,80,20,0.1,8,2);
-- Force a later cycle-write failure after the Store debit to prove the
-- entire server transaction rolls back, including pond summary and PL ledger.
reset role;
create function pg_temp.reject_cycle_fixture() returns trigger language plpgsql as $$
begin
 if new.id='ab400000-0000-0000-0000-000000000099' then
  raise exception 'Test cycle persistence failure' using errcode='22023';
 end if;
 return new;
end $$;
create trigger reject_cycle_fixture before insert on public.pond_crop_cycles
 for each row execute function pg_temp.reject_cycle_fixture();
set local role authenticated;
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000002',
   'ab400000-0000-0000-0000-000000000099',60,current_date,date_trunc('month',current_date)::date,
   11,'Store hatchery','VANNAMEI',null,true);
  raise exception 'FAILED: test cycle persistence failure did not fire';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_start((public.get_store_pl_balance('ab200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=100,
 'Failure after allocation restores PL balance');
select pg_temp.check_start((select count(id)=0 from public.store_pl_records
 where id='ab400000-0000-0000-0000-000000000099'),'Failure after allocation leaves no debit');
select pg_temp.check_start((select stocking_date is null and purchased_pl=0 and bonus_pl=0
 from public.ponds where id='ab300000-0000-0000-0000-000000000002'),'Failure after allocation restores pond summary');
reset role;
drop trigger reject_cycle_fixture on public.pond_crop_cycles;
set local role authenticated;
-- DOC 2 requires the previous feed, and failures cannot debit the Store.
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000002',
   'ab400000-0000-0000-0000-000000000002',60,current_date-2,date_trunc('month',current_date)::date,
   11,'Store hatchery','VANNAMEI',null,true);
  raise exception 'FAILED: DOC 2 missing feed accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_start((public.get_store_pl_balance('ab200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=100,
 'Missing-feed failure does not debit Store');
select pg_temp.check_start((select count(*)=0 from public.pond_crop_cycles
 where id='ab400000-0000-0000-0000-000000000002'),'Missing-feed failure creates no cycle');
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000002',
 'ab400000-0000-0000-0000-000000000002',60,current_date-2,date_trunc('month',current_date)::date,
 11,'Store hatchery','VANNAMEI',1.125,true);
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000002',
 'ab400000-0000-0000-0000-000000000002',60,current_date-2,date_trunc('month',current_date)::date,
 11,'Store hatchery','VANNAMEI',1.125,true);
select pg_temp.check_start((public.get_store_pl_balance('ab200000-0000-0000-0000-000000000001')-'remaining_cost')=
 '{"purchased_pl":32,"bonus_pl":8,"total_pl":40}'::jsonb,'Store allocation and retry debit exactly once');
select pg_temp.check_start((select purchased_pl=48 and bonus_pl=12 and check_tray_count=11
 from public.ponds where id='ab300000-0000-0000-0000-000000000002'),'Proportional purchased/bonus mix and manual trays persist');
select pg_temp.check_start((select from_store and previous_feed_kg=1.125 from public.pond_crop_cycles
 where id='ab400000-0000-0000-0000-000000000002'),'Cycle source and previous feed persist');
reset role;
select pg_temp.check_start((select removing and purchased_pl=48 and bonus_pl=12 and each_pl_price_rupees=0
 and total_pl_price=0 and transportation_charges=0 and record_date=current_date-2
 from public.store_pl_records where id='ab400000-0000-0000-0000-000000000002'),'Allocation does not invent purchase or transport cost');
select pg_temp.check_start((select count(*)=0 from public.manual_expenses
 where pond_id in ('ab300000-0000-0000-0000-000000000001','ab300000-0000-0000-0000-000000000002')),'No pond expense invented');
set local role authenticated;
-- Every retry field is checked, including the explicit source and hatchery.
do $$ declare changed jsonb; begin
 for changed in select * from jsonb_array_elements('[{"pond":"ab300000-0000-0000-0000-000000000003"},{"total":59},{"date":1},{"batch":1},{"trays":12},{"hatchery":"Different"},{"species":"TIGER"},{"feed":2},{"source":false}]'::jsonb) loop
  begin
   perform public.start_pond_cycle(coalesce((changed->>'pond')::uuid,'ab300000-0000-0000-0000-000000000002'),
    'ab400000-0000-0000-0000-000000000002',coalesce((changed->>'total')::bigint,60),
    current_date-2+coalesce((changed->>'date')::int,0),
    (date_trunc('month',current_date)+coalesce((changed->>'batch')::int,0)*interval '1 month')::date,
    coalesce((changed->>'trays')::int,11),coalesce(changed->>'hatchery','Store hatchery'),
    coalesce((changed->>'species')::public.species,'VANNAMEI'),coalesce((changed->>'feed')::numeric,1.125),
    coalesce((changed->>'source')::boolean,true));
   raise exception 'FAILED: changed Start Cycle request accepted: %',changed;
  exception when sqlstate '22023' then null; end;
 end loop;
 begin
  perform public.create_pond_cycle('ab300000-0000-0000-0000-000000000002',
   'ab400000-0000-0000-0000-000000000002',60,current_date-2,date_trunc('month',current_date)::date,
   11,'Store hatchery','VANNAMEI',1.125);
  raise exception 'FAILED: Store request accepted through outside legacy API';
 exception when sqlstate '22023' then null; end;
end $$;
-- Empty the remaining balance; a committed retry still succeeds at zero.
select public.save_store_pl_record('ab500000-0000-0000-0000-000000000002',
 'ab200000-0000-0000-0000-000000000001',current_date,true,32,8,0,0,0);
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000002',
 'ab400000-0000-0000-0000-000000000002',60,current_date-2,date_trunc('month',current_date)::date,
 11,'Store hatchery','VANNAMEI',1.125,true);
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000003',
   'ab400000-0000-0000-0000-000000000003',1,current_date,date_trunc('month',current_date)::date,
   3,'No stock','VANNAMEI',null,true);
  raise exception 'FAILED: insufficient Store PL accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_start((select count(*)=0 from public.pond_crop_cycles
 where id='ab400000-0000-0000-0000-000000000003'),'Insufficient-stock failure creates no cycle');
select pg_temp.check_start((select count(id)=0 from public.store_pl_records
 where id='ab400000-0000-0000-0000-000000000003'),'Insufficient-stock failure creates no ledger entry');
-- Trays permit 1..100 and reject a blank, zero, or out-of-range manual value.
do $$ declare trays integer; begin
 foreach trays in array array[null,0,101] loop
  begin
   perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000003',
    gen_random_uuid(),1,current_date,date_trunc('month',current_date)::date,trays,'Hatchery','VANNAMEI',null,false);
   raise exception 'FAILED: invalid manual tray count accepted';
  exception when sqlstate '22023' then null; end;
 end loop;
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000003',
   gen_random_uuid(),1,current_date+1,date_trunc('month',current_date)::date,1,'Hatchery','VANNAMEI',null,false);
  raise exception 'FAILED: future stocking accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000003',
   gen_random_uuid(),1,current_date,date_trunc('month',current_date)::date,1,'Hatchery','VANNAMEI',null,null);
  raise exception 'FAILED: blank source accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000003',
 'ab400000-0000-0000-0000-000000000003',1,current_date,date_trunc('month',current_date)::date,100,'Hatchery','VANNAMEI',null,false);
-- A bonus-only balance is valid for stocking; floor rounding also works for a
-- total smaller than the balance (2 of 3, with one bonus => two purchased).
select public.save_store_pl_record('ab500000-0000-0000-0000-000000000003',
 'ab200000-0000-0000-0000-000000000001',current_date,false,2,1,0,0,0);
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000004',
 'ab400000-0000-0000-0000-000000000004',2,current_date,date_trunc('month',current_date)::date,1,'Rounding','VANNAMEI',null,true);
select pg_temp.check_start((select purchased_pl=2 and bonus_pl=0 from public.ponds
 where id='ab300000-0000-0000-0000-000000000004'),'Proportional rounding preserves whole PL');
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000005',
 'ab400000-0000-0000-0000-000000000005',1,current_date,date_trunc('month',current_date)::date,1,'Bonus only','VANNAMEI',null,true);
select pg_temp.check_start((select purchased_pl=0 and bonus_pl=1 from public.ponds
 where id='ab300000-0000-0000-0000-000000000005'),'Bonus-only remaining Store balance can be stocked');
-- A saved manual removal ID cannot be repurposed as a free crop allocation,
-- even when its quantities, date and zero prices match the next split exactly.
select public.save_store_pl_record('ab500000-0000-0000-0000-000000000005',
 'ab200000-0000-0000-0000-000000000001',current_date,false,80,20,0,0,0);
select public.save_store_pl_record('ab400000-0000-0000-0000-000000000008',
 'ab200000-0000-0000-0000-000000000001',current_date,true,8,2,0,0,0);
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000008',
   'ab400000-0000-0000-0000-000000000008',10,current_date,date_trunc('month',current_date)::date,
   1,'Reused removal','VANNAMEI',null,true);
  raise exception 'FAILED: manual PL removal reused as a new crop';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_start((public.get_store_pl_balance('ab200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=90,
 'Reused-removal failure preserves Store stock');
select public.save_store_pl_record('ab500000-0000-0000-0000-000000000006',
 'ab200000-0000-0000-0000-000000000001',current_date,true,72,18,0,0,0);
-- The old one-billion cycle bound can be represented by a Store transfer.
select public.save_store_pl_record('ab500000-0000-0000-0000-000000000004',
 'ab200000-0000-0000-0000-000000000001',current_date,false,1000000000,0,0,0,0);
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000006',
 'ab400000-0000-0000-0000-000000000006',1000000000,current_date,date_trunc('month',current_date)::date,1,'Max PL','VANNAMEI',null,true);
select pg_temp.check_start((public.get_store_pl_balance('ab200000-0000-0000-0000-000000000001')->>'total_pl')::bigint=0,'Maximum cycle transfers exact available PL');
-- New UI offers Vannamei; legacy API retains existing species compatibility.
select public.create_pond_cycle('ab300000-0000-0000-0000-000000000007',
 'ab400000-0000-0000-0000-000000000007',1,current_date,date_trunc('month',current_date)::date,11,'Legacy hatchery','TIGER',null);
-- Active crops cannot be overwritten, and a restarted crop must follow
-- the previous close date without erasing older crop or stocking history.
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000001',
   'ab400000-0000-0000-0000-000000000009',25,current_date,date_trunc('month',current_date)::date,
   3,'Next hatchery','VANNAMEI',null,false);
  raise exception 'FAILED: existing active crop overwritten';
 exception when sqlstate '22023' then null; end;
end $$;
select public.close_pond_cycle('ab300000-0000-0000-0000-000000000001');
reset role;
update public.ponds set closed_at=now()-interval '1 day'
 where id='ab300000-0000-0000-0000-000000000001';
update public.pond_crop_cycles set closed_at=now()-interval '1 day'
 where id='ab400000-0000-0000-0000-000000000001';
set local role authenticated;
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000001',
   'ab400000-0000-0000-0000-000000000009',25,current_date-1,date_trunc('month',current_date)::date,
   3,'Next hatchery','VANNAMEI',null,false);
  raise exception 'FAILED: stocking on prior close date accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select public.start_pond_cycle('ab300000-0000-0000-0000-000000000001',
 'ab400000-0000-0000-0000-000000000009',25,current_date,date_trunc('month',current_date)::date,
 3,'Next hatchery','VANNAMEI',null,false);
select pg_temp.check_start((select count(*)=2 from public.pond_crop_cycles
 where pond_id='ab300000-0000-0000-0000-000000000001'),'Restart preserves previous crop');
select pg_temp.check_start((select count(*)=2 from public.pond_seed_stockings
 where pond_id='ab300000-0000-0000-0000-000000000001'),'Restart preserves previous stocking');
select set_config('request.jwt.claim.sub','ab100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000002',
   'ab400000-0000-0000-0000-000000000002',60,current_date-2,date_trunc('month',current_date)::date,11,'Store hatchery','VANNAMEI',1.125,true);
  raise exception 'FAILED: foreign owner retry accepted';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','ab100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin
  perform public.start_pond_cycle('ab300000-0000-0000-0000-000000000002',
   'ab400000-0000-0000-0000-000000000002',60,current_date-2,date_trunc('month',current_date)::date,11,'Store hatchery','VANNAMEI',1.125,true);
  raise exception 'FAILED: manager started owner-only cycle';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
