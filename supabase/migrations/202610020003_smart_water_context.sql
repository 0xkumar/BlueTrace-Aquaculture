-- Preserve lab reporting bases explicitly. Historical readings stay unknown;
-- mg/L alone never establishes whether a nitrogen result is reported as N.
alter table public.pond_water_reports
  add column ammonia_basis text not null default 'unknown'
    check (ammonia_basis in ('unknown', 'nitrogen', 'compound')),
  add column nitrite_basis text not null default 'unknown'
    check (nitrite_basis in ('unknown', 'nitrogen', 'ion')),
  add column chloride numeric
    check (chloride >= 0 and chloride <= 100000),
  add column ph_morning numeric check (ph_morning between 0 and 14),
  add column ph_evening numeric check (ph_evening between 0 and 14),
  add column shrimp_distress boolean not null default false;

comment on column public.pond_water_reports.ammonia_basis is
  'nitrogen: all ammonia results as N. compound: total as NH3 equivalent, ionised as NH4+, un-ionised as NH3. unknown: lab basis unconfirmed.';
comment on column public.pond_water_reports.nitrite_basis is
  'nitrogen: NO2-N. ion: NO2. unknown: lab basis unconfirmed.';
comment on column public.pond_water_reports.chloride is 'Measured chloride in mg/L as Cl; not inferred from salinity.';
comment on column public.pond_water_reports.ph_morning is 'Morning pH on report_date; compare only with the same day evening sample.';
comment on column public.pond_water_reports.ph_evening is 'Evening pH on report_date; compare only with the same day morning sample.';
comment on column public.pond_water_reports.shrimp_distress is 'Farmer observed surface crowding, weak swimming or unusual mortality at sampling; not a disease diagnosis.';

-- Existing RLS, crop ownership and insert validation continue to cover these
-- columns. Optional context must not make historical panels look measured.
notify pgrst, 'reload schema';
