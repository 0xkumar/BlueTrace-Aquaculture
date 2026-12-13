\set ON_ERROR_STOP on
do $$ begin
 if (select count(*)<>1 from public.pond_water_reports where pond_id='f1300000-0000-0000-0000-000000000001') then
  raise exception 'FAILED: concurrent Water reports duplicated'; end if;
 if (select count(*)<>1 from public.pond_vibrio_reports where pond_id='f1300000-0000-0000-0000-000000000001') then
  raise exception 'FAILED: concurrent Microbiology reports duplicated'; end if;
end $$;
