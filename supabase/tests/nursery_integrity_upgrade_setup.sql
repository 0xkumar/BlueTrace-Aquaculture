\set ON_ERROR_STOP on
-- Run against the schema immediately before the integrity repair.
begin;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('df010000-0000-0000-0000-000000000001','+919700009904','{"full_name":"Nursery upgrade owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('df020000-0000-0000-0000-000000000001','Nursery upgrade farm','df010000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','df010000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'farm_id','df020000-0000-0000-0000-000000000001','name','Upgrade source',
 'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null) source \gset
select public.create_pond_with_initial_costs(jsonb_build_object(
 'farm_id','df020000-0000-0000-0000-000000000001','name','Upgrade target',
 'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null) target \gset
select public.start_pond_crop(:'source',gen_random_uuid(),500000,current_date-25,date_trunc('month',current_date)::date,
 3,'Upgrade hatchery','VANNAMEI',1000,false,'Upgrade crop');
select id crop from public.pond_crop_cycles where pond_id=:'source' and closed_at is null \gset
select public.save_other_expense_inputs(:'source',:'crop',current_date,
 '[{"id":"df030000-0000-0000-0000-000000000001","type":"Electricity","amount":100}]'::jsonb);
select public.shift_nursery_crop_with_measurements('df040000-0000-0000-0000-000000000001',:'source',:'target',100000,current_date,250,2.5,'g');
select public.delete_other_expense_input(:'source',:'crop','df030000-0000-0000-0000-000000000001',
 (select updated_at from public.manual_expenses where id='df030000-0000-0000-0000-000000000001'));
do $$ begin
 if not exists(select 1 from public.pond_nursery_transfers t join public.pond_nursery_transfer_allocations a on a.transfer_id=t.id
   where t.id='df040000-0000-0000-0000-000000000001' and t.inherited_feed_kg=0 and a.other_cost_rupees=20
    and t.destination_pond_id<>t.previous_destination_pond_id) then
  raise exception 'FAILED: legacy stale-cost, opening-feed and duplicate-pond fixture did not reproduce';
 end if;
end $$;
commit;
