-- Colony counts now belong in the separate Vibrio report. Keep historical
-- water values, while allowing new chemistry reports to omit both counts.
alter table public.pond_water_reports
  drop constraint if exists water_full_panel_required;
alter table public.pond_water_reports
  add constraint water_full_panel_required check (
    total_alkalinity is not null and bicarbonates is not null and
    calcium is not null and magnesium is not null and
    total_hardness is not null and potassium is not null and
    total_ammonia is not null and nitrates is not null
  ) not valid;

notify pgrst, 'reload schema';
