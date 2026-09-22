-- Versioned growth benchmark and immutable-at-entry pond growth snapshots.
-- The AP Vannamei v1 points below use the farmer-supplied anchor values and
-- linear interpolation until the complete source chart is supplied.

create table if not exists public.growth_benchmarks (
  id uuid primary key default gen_random_uuid(),
  species public.species not null,
  region_code text not null default 'AP',
  version text not null,
  source text,
  active boolean not null default false,
  created_at timestamptz not null default now(),
  unique(species, region_code, version)
);

create unique index if not exists growth_benchmarks_one_active_per_region
  on public.growth_benchmarks(species, region_code) where active;

create table if not exists public.growth_benchmark_days (
  benchmark_id uuid not null references public.growth_benchmarks(id) on delete cascade,
  doc integer not null check(doc between 1 and 150),
  expected_abw_g numeric(8,3) not null check(expected_abw_g > 0),
  primary key(benchmark_id, doc)
);

create table if not exists public.pond_growth_observations (
  id uuid primary key default gen_random_uuid(),
  pond_id uuid not null references public.ponds(id) on delete cascade,
  observation_date date not null,
  doc integer not null check(doc > 0),
  count_per_kg numeric(10,2) not null check(count_per_kg > 0),
  abw_g numeric(10,4) not null check(abw_g > 0),
  benchmark_id uuid not null references public.growth_benchmarks(id),
  benchmark_version text not null,
  expected_abw_g numeric(10,4) not null check(expected_abw_g > 0),
  performance_percentage numeric(10,4) not null check(performance_percentage > 0),
  growth_status text not null check(growth_status in ('POOR','AVERAGE','GOOD','EXCELLENT')),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(pond_id, observation_date)
);

create index if not exists pond_growth_observations_pond_date
  on public.pond_growth_observations(pond_id, observation_date desc);

create or replace function public.capture_pond_growth_observation()
returns trigger language plpgsql security definer set search_path=public as $$
declare
  v_pond public.ponds;
  v_doc integer;
  v_benchmark public.growth_benchmarks;
  v_expected numeric;
  v_abw numeric;
  v_performance numeric;
  v_status text;
begin
  select * into v_pond from public.ponds where id = new.pond_id;
  if not found or v_pond.stocking_date is null then return new; end if;

  v_doc := new.sample_date - v_pond.stocking_date + 1;
  if v_doc < 1 then return new; end if;

  select b.* into v_benchmark
  from public.growth_benchmarks b
  where b.species = v_pond.species and b.region_code = 'AP' and b.active
  order by b.created_at desc
  limit 1;
  if not found then return new; end if;

  select expected_abw_g into v_expected
  from public.growth_benchmark_days
  where benchmark_id = v_benchmark.id and doc = v_doc;
  if not found then return new; end if;

  v_abw := 1000.0 / new.count_value;
  v_performance := v_abw / v_expected * 100.0;
  v_status := case
    when v_performance < 80 then 'POOR'
    when v_performance < 95 then 'AVERAGE'
    when v_performance <= 115 then 'GOOD'
    else 'EXCELLENT'
  end;

  insert into public.pond_growth_observations(
    pond_id, observation_date, doc, count_per_kg, abw_g, benchmark_id,
    benchmark_version, expected_abw_g, performance_percentage, growth_status,
    created_by
  ) values (
    new.pond_id, new.sample_date, v_doc, new.count_value, v_abw,
    v_benchmark.id, v_benchmark.version, v_expected, v_performance, v_status,
    new.entered_by
  ) on conflict(pond_id, observation_date) do update set
    doc = excluded.doc,
    count_per_kg = excluded.count_per_kg,
    abw_g = excluded.abw_g,
    benchmark_id = excluded.benchmark_id,
    benchmark_version = excluded.benchmark_version,
    expected_abw_g = excluded.expected_abw_g,
    performance_percentage = excluded.performance_percentage,
    growth_status = excluded.growth_status,
    created_by = excluded.created_by,
    updated_at = now();
  return new;
end $$;

drop trigger if exists count_sample_capture_growth on public.count_samples;
create trigger count_sample_capture_growth
after insert or update of count_value, sample_date on public.count_samples
for each row execute function public.capture_pond_growth_observation();

insert into public.growth_benchmarks(species, region_code, version, source, active)
values (
  'VANNAMEI',
  'AP',
  'AP_VANNAMEI_V1',
  'Farmer-supplied DOC anchors; linearly interpolated pending complete benchmark chart.',
  true
) on conflict(species, region_code, version) do update set active = true;

with benchmark as (
  select id from public.growth_benchmarks
  where species = 'VANNAMEI' and region_code = 'AP' and version = 'AP_VANNAMEI_V1'
), anchors(doc, expected_abw_g) as (
  values
    (1, 0.050::numeric),
    (20, 0.750::numeric),
    (30, 3.500::numeric),
    (31, 3.750::numeric),
    (32, 4.000::numeric),
    (54, 9.700::numeric),
    (55, 10.000::numeric),
    (150, 34.500::numeric)
), interpolated as (
  select
    series.doc,
    round(
      left_anchor.expected_abw_g +
      (right_anchor.expected_abw_g - left_anchor.expected_abw_g) *
      (series.doc - left_anchor.doc)::numeric /
      (right_anchor.doc - left_anchor.doc),
      3
    ) as expected_abw_g
  from anchors left_anchor
  join lateral (
    select * from anchors a where a.doc > left_anchor.doc order by a.doc limit 1
  ) right_anchor on true
  join lateral generate_series(left_anchor.doc, right_anchor.doc - 1) series(doc) on true
  union all select doc, expected_abw_g from anchors where doc = 150
)
insert into public.growth_benchmark_days(benchmark_id, doc, expected_abw_g)
select benchmark.id, interpolated.doc, interpolated.expected_abw_g
from benchmark cross join interpolated
on conflict(benchmark_id, doc) do nothing;

-- One-time snapshots for existing historical count records. New and corrected
-- records are captured automatically by the trigger above.
insert into public.pond_growth_observations(
  pond_id, observation_date, doc, count_per_kg, abw_g, benchmark_id,
  benchmark_version, expected_abw_g, performance_percentage, growth_status,
  created_by
)
select
  c.pond_id,
  c.sample_date,
  c.sample_date - p.stocking_date + 1,
  c.count_value,
  1000.0 / c.count_value,
  b.id,
  b.version,
  d.expected_abw_g,
  (1000.0 / c.count_value) / d.expected_abw_g * 100.0,
  case
    when (1000.0 / c.count_value) / d.expected_abw_g * 100.0 < 80 then 'POOR'
    when (1000.0 / c.count_value) / d.expected_abw_g * 100.0 < 95 then 'AVERAGE'
    when (1000.0 / c.count_value) / d.expected_abw_g * 100.0 <= 115 then 'GOOD'
    else 'EXCELLENT'
  end,
  c.entered_by
from public.count_samples c
join public.ponds p on p.id = c.pond_id
join public.growth_benchmarks b
  on b.species = p.species and b.region_code = 'AP' and b.active
join public.growth_benchmark_days d
  on d.benchmark_id = b.id and d.doc = c.sample_date - p.stocking_date + 1
where c.sample_date >= p.stocking_date
on conflict(pond_id, observation_date) do nothing;

alter table public.growth_benchmarks enable row level security;
alter table public.growth_benchmark_days enable row level security;
alter table public.pond_growth_observations enable row level security;

grant select on public.growth_benchmarks, public.growth_benchmark_days,
  public.pond_growth_observations to authenticated;

create policy growth_benchmarks_authenticated_read on public.growth_benchmarks
  for select to authenticated using(true);
create policy growth_benchmark_days_authenticated_read on public.growth_benchmark_days
  for select to authenticated using(true);
create policy pond_growth_observations_member_read on public.pond_growth_observations
  for select to authenticated
  using(public.can_access_pond(pond_id) or public.is_platform_admin());

