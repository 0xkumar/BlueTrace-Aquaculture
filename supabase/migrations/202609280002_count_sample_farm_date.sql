-- A farm can be on the next calendar day while PostgreSQL is still on UTC's
-- previous day. Validate sampling dates against the pond's farm calendar.
alter table public.count_samples
  drop constraint if exists count_samples_sample_date_check;

create function public.validate_count_sample_date()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_stocking_date date;
  v_today date;
begin
  select p.stocking_date, (now() at time zone f.timezone)::date
    into v_stocking_date, v_today
    from public.ponds p
    join public.farms f on f.id = p.farm_id
    where p.id = new.pond_id;

  if new.sample_date is null or new.sample_date < v_stocking_date
      or new.sample_date > v_today then
    raise exception 'Choose a sampling date during the active cycle'
      using errcode = '22023';
  end if;
  return new;
end $$;

create trigger validate_count_sample_date
  before insert or update of sample_date, pond_id on public.count_samples
  for each row execute function public.validate_count_sample_date();

revoke all on function public.validate_count_sample_date() from public, anon, authenticated;
