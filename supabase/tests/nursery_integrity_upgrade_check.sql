\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','df010000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare t public.pond_nursery_transfers; begin
 select * into strict t from public.pond_nursery_transfers where id='df040000-0000-0000-0000-000000000001';
 if t.inherited_feed_kg<>200 or not exists(select 1 from public.pond_nursery_transfer_allocations
   where transfer_id=t.id and other_cost_rupees=0) then
  raise exception 'FAILED: upgrade did not repair existing carried feed and deleted-expense costs';
 end if;
 if (select count(*) from public.ponds where farm_id='df020000-0000-0000-0000-000000000001')<>3 or
   not exists(select 1 from public.ponds where id=t.previous_destination_pond_id) or
   not exists(select 1 from public.ponds where id=t.destination_pond_id) then
  raise exception 'FAILED: upgrade changed legacy pond identities';
 end if;
 if (select total_expenditure from public.get_pond_cycle_financials(t.source_pond_id))<>0 or
   (select total_expenditure from public.get_pond_cycle_financials(t.destination_pond_id))<>0 then
  raise exception 'FAILED: upgrade left a negative source or stranded destination expenditure';
 end if;
end $$;
rollback;
