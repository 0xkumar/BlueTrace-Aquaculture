\set ON_ERROR_STOP on
begin;
do $$ declare farm uuid; n integer; begin
 for n in 1..2 loop
  farm:=('ed200000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid;
  if (select sum(case when removing then -total_pl else total_pl end) from public.store_pl_records where farm_id=farm)<>0 then
    raise exception 'FAILED: racing edits/removal spent PL incorrectly'; end if;
  if (select sum(cost_delta) from public.store_pl_cost_movements where farm_id=farm)<>0 then
    raise exception 'FAILED: racing edits/removal spent carrying cost incorrectly'; end if;
 end loop;
 if (select count(*) from public.pond_cycle_edit_requests where id in
   ('ed700000-0000-0000-0000-000000000001','ed700000-0000-0000-0000-000000000002'))<>1 then
   raise exception 'FAILED: exactly one competing edit should succeed'; end if;
 if (select count(*) from public.store_pl_records where id in
   ('ed700000-0000-0000-0000-000000000003','ed700000-0000-0000-0000-000000000004'))<>1 then
   raise exception 'FAILED: exactly one competing edit/manual removal should succeed'; end if;
 if (select sum(total_stocked_pl) from public.ponds where farm_id='ed200000-0000-0000-0000-000000000001')<>220000 then
   raise exception 'FAILED: edit race stocked incorrect total PL'; end if;
end $$;
rollback;
