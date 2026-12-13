\set ON_ERROR_STOP on
do $$ begin
 if (select count(*)<>1 or sum(weight_kg)<>100 or sum(total_price)<>20000 from public.pond_harvest_records where pond_id='f2300000-0000-0000-0000-000000000001') then
  raise exception 'FAILED: concurrent clients created multiple harvests for one pond/day'; end if;
end $$;
