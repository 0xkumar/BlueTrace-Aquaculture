\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
select set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007');
 if h->'feeds'->0->>'display_name_snapshot' is distinct from 'History feed 1' then
  raise exception 'Repeated update changed the historical feed label'; end if;
 if (h->'cycle'->>'cycle_number')::integer<>7 or (h->'financials'->>'total_expenditure')::numeric<>197 then
  raise exception 'Repeated update changed the permanent cycle or recorded costs'; end if;
 if jsonb_array_length(public.get_pond_cycles('af300000-0000-0000-0000-000000000001'))<>10 then
  raise exception 'Repeated update changed the retained cycle count'; end if;
end $$;
rollback;
