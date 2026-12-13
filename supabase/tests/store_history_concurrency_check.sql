\set ON_ERROR_STOP on
do $$ declare first_entry public.inventory_receipts; second_entry public.inventory_receipts; begin
 select * into first_entry from public.inventory_receipts where id in ('b8500000-0000-0000-0000-000000000002','b8500000-0000-0000-0000-000000000003') order by fifo_sequence limit 1;
 select * into second_entry from public.inventory_receipts where id in ('b8500000-0000-0000-0000-000000000002','b8500000-0000-0000-0000-000000000003') order by fifo_sequence desc limit 1;
 if first_entry.previous_quantity<>200 or first_entry.quantity_after<>200+first_entry.quantity
   or second_entry.previous_quantity<>first_entry.quantity_after or second_entry.quantity_after<>3200 then
   raise exception 'FAILED: Concurrent additions did not record serial before/after balances';
 end if;
 if (select sum(r.remaining) from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id where p.farm_id='b8200000-0000-0000-0000-000000000001')<>3200 then
   raise exception 'FAILED: Concurrent additions changed total quantity';
 end if;
end $$;
