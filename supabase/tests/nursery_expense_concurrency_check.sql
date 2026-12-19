\set ON_ERROR_STOP on
do $$ begin
 if (select other_cost_rupees from public.pond_nursery_transfer_allocations where transfer_id='de050000-0000-0000-0000-000000000001')<>40 or
 (select other_cost_rupees from public.pond_nursery_transfer_allocations where transfer_id='de050000-0000-0000-0000-000000000002')<>20 or
 (select amount from public.manual_expenses where id='de060000-0000-0000-0000-000000000001')<>200 then
 raise exception 'FAILED: concurrent expense/transfer lost a downstream correction'; end if;
end $$;
