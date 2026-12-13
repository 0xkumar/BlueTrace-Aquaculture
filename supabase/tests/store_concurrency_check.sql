\set ON_ERROR_STOP on
create or replace function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
select pg_temp.assert_true((select sum(remaining)=0 and sum(quantity)=50 from public.inventory_receipts where id='d5000000-0000-0000-0000-000000000099'),'Concurrent writers cannot oversell');
select pg_temp.assert_true((select coalesce(sum(quantity),0) from public.inventory_allocations where receipt_id='d5000000-0000-0000-0000-000000000099')+(select coalesce(sum(quantity),0) from public.inventory_removal_allocations where receipt_id='d5000000-0000-0000-0000-000000000099')=50,'The only 50 kg is allocated exactly once');
