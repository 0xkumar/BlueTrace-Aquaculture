-- Quick Treatment records can be dated, named by the farmer, and saved
-- without inventing a quantity. Existing catalog-based entries remain valid.
alter table public.pond_application_entries
  alter column quantity drop not null,
  add column treatment_date date,
  add column product_type text check (product_type in ('POWDER', 'LIQUID'));

create function public.validate_treatment_record()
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

  new.treatment_date := coalesce(new.treatment_date, v_today);
  if new.treatment_date < v_stocking_date or new.treatment_date > v_today then
    raise exception 'Choose a treatment date during the active cycle'
      using errcode = '22023';
  end if;
  if nullif(btrim(new.display_name_snapshot), '') is null then
    raise exception 'Enter a treatment product name'
      using errcode = '22023';
  end if;
  return new;
end $$;

create trigger validate_treatment_record
  before insert or update of treatment_date, pond_id, display_name_snapshot
  on public.pond_application_entries
  for each row execute function public.validate_treatment_record();

revoke all on function public.validate_treatment_record() from public, anon, authenticated;

notify pgrst, 'reload schema';
