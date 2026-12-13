do $$ begin
  if not exists(select 1 from public.pond_water_reports
    where pond_id='ae400000-0000-0000-0000-000000000001'
      and nitrates=2.5 and nitrites is null and days_of_culture is null) then
    raise exception 'Existing nitrate measurement changed meaning during upgrade';
  end if;
end $$;
delete from public.pond_water_reports where pond_id='ae400000-0000-0000-0000-000000000001';
delete from public.pond_seed_stockings where pond_id='ae400000-0000-0000-0000-000000000001';
delete from public.pond_crop_cycles where pond_id='ae400000-0000-0000-0000-000000000001';
delete from public.ponds where id='ae400000-0000-0000-0000-000000000001';
delete from public.farms where id='ae200000-0000-0000-0000-000000000001';
delete from public.audit_logs where actor_user_id='ae100000-0000-0000-0000-000000000001';
delete from auth.users where id='ae100000-0000-0000-0000-000000000001';
