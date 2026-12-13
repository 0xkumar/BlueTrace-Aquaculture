\set ON_ERROR_STOP on
do $$ declare v_quantity numeric; v_cost numeric; v_count integer; v_expense numeric;
begin
 select sum(quantity_delta),sum(cost_delta),count(*) filter(where quantity_delta<0)
 into v_quantity,v_cost,v_count from public.store_pl_cost_movements
 where farm_id='ae200000-0000-0000-0000-000000000003';
 if v_quantity<>400 or v_cost<>400 or v_count<>1 then
  raise exception 'FAILED: concurrent removal/stocking overspent PL carrying value: %, %, %',v_quantity,v_cost,v_count;
 end if;
 select sum(amount) into v_expense from public.manual_expenses
 where store_pl_record_id='ae400000-0000-0000-0000-000000000001';
 if exists(select 1 from public.pond_crop_cycles where id='ae400000-0000-0000-0000-000000000001') then
  if v_expense is distinct from 600 then raise exception 'FAILED: winning cycle has wrong landed expense'; end if;
 elsif v_expense is not null then raise exception 'FAILED: failed cycle left an expense';
 end if;
end $$;
