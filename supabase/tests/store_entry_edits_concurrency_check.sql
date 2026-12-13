\set ON_ERROR_STOP on
do $$ begin
 if exists(select 1 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
  where p.farm_id='a1c20000-0000-0000-0000-000000000001' and (r.remaining<0 or r.quantity<r.remaining
  or r.quantity<>r.remaining+coalesce((select sum(quantity) from public.inventory_allocations where receipt_id=r.id),0)
    +coalesce((select sum(quantity) from public.inventory_removal_allocations where receipt_id=r.id),0))) then
  raise exception 'FAILED: race broke receipt conservation'; end if;
 if not exists(select 1 from public.inventory_receipts where id='a1c50000-0000-0000-0000-000000000003'
  and revision=1 and quantity in (60,70)) then raise exception 'FAILED: optimistic revision race lost update'; end if;
 if (select count(*) from public.store_entry_edit_requests where entry_id='a1c50000-0000-0000-0000-000000000003')<>1 then
  raise exception 'FAILED: rejected race left an audit entry'; end if;
 if exists(select 1 from (select sum(case when removing then -purchased_pl else purchased_pl end) purchased,
   sum(case when removing then -bonus_pl else bonus_pl end) bonus from public.store_pl_records
   where farm_id='a1c20000-0000-0000-0000-000000000001') s where purchased<0 or bonus<0) then
   raise exception 'FAILED: PL edit race oversold stock'; end if;
end $$;
