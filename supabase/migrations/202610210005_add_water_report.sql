begin;
-- Carbonates are stored independently; historical lab results are not inferred.
alter table public.pond_water_reports add column if not exists carbonates numeric
  check (carbonates >= 0 and carbonates < 'Infinity'::numeric);
comment on column public.pond_water_reports.carbonates is 'Carbonates (CO3) entered in Add Water Report; historical reports remain null.';
alter table public.pond_water_reports drop constraint if exists water_full_panel_required;
alter table public.pond_water_reports add constraint water_full_panel_required check (
  total_alkalinity is not null and bicarbonates is not null and
  calcium is not null and magnesium is not null and total_hardness is not null and
  potassium is not null and sodium is not null and total_ammonia is not null and
  un_ionised_ammonia is not null and nitrites is not null and days_of_culture is not null and
  (carbonates is not null or (ionised_ammonia is not null and pond_area_acres is not null and water_depth_feet is not null))
) not valid;

-- Retain the installed crop/DOC calculation and security checks. Earlier manual
-- repair packages used a different DOC convention; this UI change must not
-- silently switch that convention while relaxing the area requirement.
do $$
declare definition text;
begin
  definition:=pg_get_functiondef('public.validate_water_report_parameters()'::regprocedure);
  if strpos(definition,'new.carbonates is null')=0 then
    if strpos(definition,'new.pond_area_acres is null')=0 then
      raise exception 'Apply the existing water-report parameter update first';
    end if;
    execute replace(definition,'new.pond_area_acres is null',
      '(new.carbonates is null and new.pond_area_acres is null)');
  end if;
end $$;
revoke all on function public.validate_water_report_parameters() from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
