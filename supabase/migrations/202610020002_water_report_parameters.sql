-- Keep historical nitrate measurements as nitrate measurements. New reports
-- record nitrite separately, with the two ammonia fractions and pond context.
alter table public.pond_water_reports
  add column ionised_ammonia numeric(12,4)
    check (ionised_ammonia >= 0 and ionised_ammonia < 'Infinity'::numeric),
  add column un_ionised_ammonia numeric(12,4)
    check (un_ionised_ammonia >= 0 and un_ionised_ammonia < 'Infinity'::numeric),
  add column nitrites numeric(12,4)
    check (nitrites >= 0 and nitrites < 'Infinity'::numeric),
  add column days_of_culture integer check (days_of_culture >= 1),
  add column pond_area_acres numeric(12,4)
    check (pond_area_acres between 0.0001 and 25000),
  add column water_depth_feet numeric(8,2)
    check (water_depth_feet > 0 and water_depth_feet <= 100);

comment on column public.pond_water_reports.nitrates is
  'Historical nitrate readings. Do not reinterpret them as nitrite readings.';
comment on column public.pond_water_reports.pond_area_acres is
  'Area at report time; taken from the mapped boundary when available, otherwise entered for an unmapped legacy pond.';

alter table public.pond_water_reports
  drop constraint water_full_panel_required;
alter table public.pond_water_reports
  add constraint water_full_panel_required check (
    total_alkalinity is not null and bicarbonates is not null and
    calcium is not null and magnesium is not null and
    total_hardness is not null and potassium is not null and
    total_ammonia is not null and ionised_ammonia is not null and
    un_ionised_ammonia is not null and nitrites is not null and
    days_of_culture is not null and pond_area_acres is not null and
    water_depth_feet is not null
  ) not valid;

create function public.validate_water_report_parameters()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_pond public.ponds;
begin
  select * into v_pond from public.ponds where id=new.pond_id;
  if not found or not public.can_write_pond(new.pond_id) then
    raise exception 'Not authorized for this pond' using errcode='42501';
  end if;
  -- These contextual values cannot be spoofed by a caller. A legacy pond
  -- without a mapped boundary can supply an area for this report only.
  new.days_of_culture := new.report_date-v_pond.stocking_date+1;
  if v_pond.area_square_meters is not null then
    new.pond_area_acres := round((v_pond.area_square_meters / 4046.8564224)::numeric,4);
  end if;
  if new.days_of_culture < 1 or new.pond_area_acres is null or
      new.pond_area_acres not between 0.0001 and 25000 then
    raise exception 'Report date and pond area must match the active pond'
      using errcode='22023';
  end if;
  return new;
end $$;
create trigger validate_water_report_parameters
  before insert on public.pond_water_reports
  for each row execute function public.validate_water_report_parameters();
revoke all on function public.validate_water_report_parameters() from public,anon,authenticated;

notify pgrst, 'reload schema';
