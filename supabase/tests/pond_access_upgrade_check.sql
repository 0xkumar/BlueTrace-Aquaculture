do $$ begin
  if not exists(select 1 from public.farm_members
    where user_id='aa100000-0000-0000-0000-000000000002' and default_permission_level='READ') then
    raise exception 'Existing READ invitation became WRITE during upgrade';
  end if;
end $$;
delete from public.farms where id='aa200000-0000-0000-0000-000000000001';
delete from auth.users where id in ('aa100000-0000-0000-0000-000000000001','aa100000-0000-0000-0000-000000000002');
