-- Feed and pond applications belong to an active crop. Prevent every client,
-- including older APKs and direct API calls, from recording them before the
-- pond has valid stocking details.
create or replace function public.require_stocked_pond_operation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (
    select 1
    from public.ponds p
    where p.id = new.pond_id
      and p.stocking_date is not null
      and p.total_stocked_pl > 0
  ) then
    raise exception 'Stock this pond before adding feed or pond applications'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists require_stocking_for_feed on public.pond_feed_entries;
create trigger require_stocking_for_feed
before insert or update on public.pond_feed_entries
for each row execute function public.require_stocked_pond_operation();

drop trigger if exists require_stocking_for_application on public.pond_application_entries;
create trigger require_stocking_for_application
before insert or update on public.pond_application_entries
for each row execute function public.require_stocked_pond_operation();

revoke all on function public.require_stocked_pond_operation() from public, anon, authenticated;
