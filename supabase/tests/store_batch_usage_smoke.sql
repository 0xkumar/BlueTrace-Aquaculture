\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('b1100000-0000-0000-0000-000000000001','+919700000101','{"full_name":"Batch owner"}'),
 ('b1100000-0000-0000-0000-000000000002','+919700000102','{"full_name":"Batch worker"}'),
 ('b1100000-0000-0000-0000-000000000003','+919700000103','{"full_name":"Scoped manager"}'),
 ('b1100000-0000-0000-0000-000000000004','+919700000104','{"full_name":"Unrelated farmer"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('b2200000-0000-0000-0000-000000000001','Batch farm','b1100000-0000-0000-0000-000000000001','UTC'),
 ('b2200000-0000-0000-0000-000000000002','Second farm','b1100000-0000-0000-0000-000000000001','UTC');
select set_config('request.jwt.claim.sub','b1100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare i integer; p uuid; begin
  for i in 1..10 loop
    p:=md5('batch-pond-'||i)::uuid;
    perform public.create_pond_with_initial_costs(jsonb_build_object(
      'id',p,'farm_id','b2200000-0000-0000-0000-000000000001',
      'name','Pond '||i,'species','VANNAMEI',
      'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
    perform public.create_pond_cycle(p,md5('batch-old-'||i)::uuid,10000,
      current_date-120+i,date_trunc('month',current_date-100)::date,3,'Hatchery','VANNAMEI');
    insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by)
      values(p,current_date-100,'Electricity',100,auth.uid());
    -- A failed first pond retains costs and has zero revenue.
    if i>1 then
      insert into public.pond_harvest_records(pond_id,crop_id,harvest_date,is_partial,
        weight_kg,count_per_kg,price_per_kg,total_price,entered_by)
        values(p,md5('batch-old-'||i)::uuid,
          case when i<=5 then current_date-60 else current_date-1 end,
          false,10,50,20,200,auth.uid());
    end if;
    if i<=5 then perform public.close_pond_cycle(p); end if;
  end loop;
end $$;
reset role;
update public.pond_crop_cycles set closed_at=(current_date-60)::timestamp at time zone 'UTC'
  where id in (select md5('batch-old-'||i)::uuid from generate_series(1,5) i);
update public.ponds set closed_at=(current_date-60)::timestamp at time zone 'UTC'
  where id in (select md5('batch-pond-'||i)::uuid from generate_series(1,5) i);
-- One buyer harvest duplicates a Quick Input day; another is an independent day.
insert into public.harvests(id,pond_id,harvest_date,status) values
 (md5('batch-formal-duplicate')::uuid,md5('batch-pond-2')::uuid,current_date-60,'COMPLETED'),
 (md5('batch-formal-extra')::uuid,md5('batch-pond-2')::uuid,current_date-61,'COMPLETED'),
 (md5('batch-formal-pending')::uuid,md5('batch-pond-2')::uuid,current_date-62,'OPEN');
insert into public.harvest_finalizations(harvest_id,final_count,final_weight_kg,final_price_per_kg) values
 (md5('batch-formal-duplicate')::uuid,50,10,20),
 (md5('batch-formal-extra')::uuid,50,5,10),
 (md5('batch-formal-pending')::uuid,50,10,999);
set local role authenticated;
do $$ declare i integer; p uuid; begin
  for i in 1..5 loop
    p:=md5('batch-pond-'||i)::uuid;
    perform public.create_pond_cycle(p,md5('batch-new-'||i)::uuid,10000,
      current_date-58+i,date_trunc('month',current_date-50)::date,3,'Hatchery','VANNAMEI');
    insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by)
      values(p,current_date-40,'PL purchase',300,auth.uid());
    insert into public.pond_harvest_records(pond_id,crop_id,harvest_date,is_partial,
      weight_kg,count_per_kg,price_per_kg,total_price,entered_by)
      values(p,md5('batch-new-'||i)::uuid,current_date-1,true,20,50,20,400,auth.uid());
  end loop;
end $$;
select pg_temp.assert_true(jsonb_array_length(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001'))=15,
  'Reused physical ponds retain all 15 distinct cycles');
select pg_temp.assert_true((select count(*)=10 and sum((r->>'total_cost')::numeric)=1000
  and sum((r->>'revenue')::numeric)=1850
  from jsonb_array_elements(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')) r
  where r->>'batch_month'=date_trunc('month',current_date-100)::date::text),
  'First batch keeps short, long and failed crops; completed buyer revenue is counted once');
select pg_temp.assert_true((select count(*)=5 and sum((r->>'total_cost')::numeric)=1500
  and sum((r->>'revenue')::numeric)=2000
  from jsonb_array_elements(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')) r
  where r->>'batch_month'=date_trunc('month',current_date-50)::date::text),
  'Second batch includes only replacement crops, even with different stocking dates');
select pg_temp.assert_true((select (r->>'total_cost')::numeric=100 and (r->>'revenue')::numeric=0
  from jsonb_array_elements(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')) r
  where r->>'id'=md5('batch-old-1')::uuid::text),'Failed cycle losses remain visible');
select pg_temp.assert_true((select (r->>'has_overlapping_harvests')::boolean
  from jsonb_array_elements(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')) r
  where r->>'id'=md5('batch-old-2')::uuid::text),'Potential duplicate harvest sources are flagged');
select public.save_named_feed_record(md5('batch-pond-1')::uuid,current_date-2,'Unpriced feed',array[0,0,0,0]::numeric[],10,'08:00','');
select pg_temp.assert_true((select (r->>'has_unpriced')::boolean and (r->>'total_cost')::numeric=300
  from jsonb_array_elements(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')) r
  where r->>'id'=md5('batch-new-1')::uuid::text),'Missing prices remain visible without invented costs');
-- Batch month is mandatory at the start-cycle RPC boundary, independently of UI.
do $$ begin
  begin
    perform public.create_pond_cycle(md5('batch-pond-1')::uuid,gen_random_uuid(),10000,current_date,null,3,'Hatchery','VANNAMEI');
    raise exception 'FAILED: missing batch accepted';
  exception when sqlstate '22023' then null; end;
  begin
    perform public.create_pond_cycle(md5('batch-pond-1')::uuid,gen_random_uuid(),10000,current_date,
      date_trunc('month',current_date)::date+1,3,'Hatchery','VANNAMEI');
    raise exception 'FAILED: invalid batch accepted';
  exception when sqlstate '22023' then null; end;
end $$;
-- A nursery shift keeps both cycles in the source batch and costs cancel once.
select public.shift_nursery_crop(md5('batch-shift')::uuid,md5('batch-pond-1')::uuid,null,
  jsonb_build_object('name','Batch nursery destination','check_tray_count',3,
    'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),
  4000,current_date-1);
select pg_temp.assert_true((select d.batch_month=s.batch_month from public.pond_nursery_transfers t
  join public.pond_crop_cycles s on s.id=t.source_crop_id
  join public.pond_crop_cycles d on d.id=t.destination_crop_id
  where t.id=md5('batch-shift')::uuid),'Nursery inherits selected source batch, not shift month');
select pg_temp.assert_true((select sum((r->>'total_cost')::numeric)=1500
  from jsonb_array_elements(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')) r
  where r->>'batch_month'=date_trunc('month',current_date-50)::date::text),
  'Nursery allocations do not duplicate batch expenses');
-- An older cycle without a selected month remains readable as unassigned.
reset role;
update public.pond_crop_cycles set batch_month=null where id=md5('batch-old-10')::uuid;
insert into public.farm_members(id,farm_id,user_id,role,can_view_financials) values
 (md5('batch-worker')::uuid,'b2200000-0000-0000-0000-000000000001','b1100000-0000-0000-0000-000000000002','WORKER',false),
 (md5('batch-manager')::uuid,'b2200000-0000-0000-0000-000000000001','b1100000-0000-0000-0000-000000000003','MANAGER',true);
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level)
  values(md5('batch-manager')::uuid,md5('batch-pond-1')::uuid,'READ');
select pg_temp.assert_true(not has_function_privilege('anon','public.get_store_batch_usage(uuid)','EXECUTE'),
  'Anonymous callers cannot execute batch report');
set local role authenticated;
select pg_temp.assert_true((select count(*)=1 from jsonb_array_elements(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')) r
  where r->'batch_month'='null'::jsonb),'Legacy unassigned cycles are preserved');
select pg_temp.assert_true(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000002')='[]'::jsonb,
  'Another farm cannot inherit this farm batches');
select set_config('request.jwt.claim.sub','b1100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_true(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001')='[]'::jsonb,
  'Membership without financial permission reveals no costs');
select set_config('request.jwt.claim.sub','b1100000-0000-0000-0000-000000000003',true);
select pg_temp.assert_true(jsonb_array_length(public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001'))=2,
  'Financial permission respects individual pond access');
select set_config('request.jwt.claim.sub','b1100000-0000-0000-0000-000000000004',true);
do $$ begin
  begin
    perform public.get_store_batch_usage('b2200000-0000-0000-0000-000000000001');
    raise exception 'FAILED: cross-farm batch access';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
