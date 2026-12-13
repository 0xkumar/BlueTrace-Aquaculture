-- Extend quick records without rewriting observations already saved.
alter table public.pond_water_reports
  alter column dissolved_oxygen drop not null,
  alter column temperature drop not null,
  add column total_alkalinity numeric check (total_alkalinity >= 0),
  add column bicarbonates numeric check (bicarbonates >= 0),
  add column calcium numeric check (calcium >= 0),
  add column magnesium numeric check (magnesium >= 0),
  add column total_hardness numeric check (total_hardness >= 0),
  add column potassium numeric check (potassium >= 0),
  add column total_ammonia numeric check (total_ammonia >= 0),
  add column nitrates numeric check (nitrates >= 0),
  add column total_green_colonies numeric check (total_green_colonies >= 0),
  add column total_yellow_colonies numeric check (total_yellow_colonies >= 0);

alter table public.pond_harvest_records
  add column price_per_kg numeric(12,2) check (price_per_kg > 0),
  add column total_price numeric(16,2) check (total_price >= 0),
  add column buyer_name text not null default '';

alter table public.pond_application_entries alter column amount drop not null;

create table public.pond_feed_day_details (
  pond_id uuid not null references public.ponds(id),
  feed_date date not null,
  feeding_time time not null,
  fasting boolean not null default false,
  notes text not null default '' check (char_length(notes) <= 200),
  entered_by uuid not null references public.profiles(id),
  primary key (pond_id, feed_date)
);
alter table public.pond_feed_day_details enable row level security;
grant select, insert, update on public.pond_feed_day_details to authenticated;
create policy feed_day_read on public.pond_feed_day_details
  for select to authenticated using (public.can_access_pond(pond_id) or public.is_platform_admin());
create policy feed_day_insert on public.pond_feed_day_details
  for insert to authenticated with check (public.can_write_pond(pond_id) and entered_by = auth.uid());
create policy feed_day_update on public.pond_feed_day_details
  for update to authenticated using (public.can_write_pond(pond_id) and entered_by = auth.uid())
  with check (public.can_write_pond(pond_id) and entered_by = auth.uid());

-- Existing reports predate these fields; require them for new records.
alter table public.pond_water_reports add constraint water_full_panel_required
  check (total_alkalinity is not null and bicarbonates is not null and
         calcium is not null and magnesium is not null and total_hardness is not null and
         potassium is not null and total_ammonia is not null and nitrates is not null and
         total_green_colonies is not null and total_yellow_colonies is not null) not valid;
alter table public.pond_harvest_records add constraint harvest_price_required
  check (price_per_kg is not null and total_price is not null and
         total_price = round(weight_kg * price_per_kg, 2)) not valid;

create function public.validate_feed_day_details()
returns trigger language plpgsql security definer set search_path = '' as $$
declare p public.ponds; v_today date; v_tz text;
begin
  select * into p from public.ponds where id = new.pond_id for share;
  if not found or not public.can_write_pond(p.id) or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  if p.status <> 'ACTIVE' or p.stocking_date is null or p.total_stocked_pl <= 0 then
    raise exception 'Start a cycle before recording feed';
  end if;
  select timezone into v_tz from public.farms where id = p.farm_id;
  v_today := (now() at time zone v_tz)::date;
  if new.feed_date < p.stocking_date or new.feed_date > v_today then
    raise exception 'Choose a feeding date during the active cycle';
  end if;
  if new.fasting and exists (
    select 1 from public.pond_feed_entries
    where pond_id = new.pond_id and feed_date = new.feed_date
  ) then
    raise exception 'Remove feed entries before marking a fasting day';
  end if;
  return new;
end $$;
create trigger validate_feed_day_details
  before insert or update on public.pond_feed_day_details
  for each row execute function public.validate_feed_day_details();

revoke all on function public.validate_feed_day_details() from public, anon, authenticated;
