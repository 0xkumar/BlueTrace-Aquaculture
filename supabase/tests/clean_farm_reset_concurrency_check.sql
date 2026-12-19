\set ON_ERROR_STOP on
do $$ begin
 if exists(select 1 from public.farms where id='ad220000-0000-0000-0000-000000000001')
  or exists(select 1 from public.pond_vibrio_reports where id='ad420000-0000-0000-0000-000000000001')
  or exists(select 1 from public.farm_record_origins where farm_id='ad220000-0000-0000-0000-000000000001') then
  raise exception 'Concurrent save escaped reset cleanup';
 end if;
 if (select count(*) from public.farm_reset_requests where id='ad620000-0000-0000-0000-000000000001')<>1 then
  raise exception 'Concurrent reset did not commit exactly once';
 end if;
end $$;
