-- Keep Vibrio lab results separate from the water chemistry report.
create table public.pond_vibrio_reports (
  id uuid primary key default gen_random_uuid(),
  pond_id uuid not null references public.ponds(id),
  crop_id uuid not null references public.pond_crop_cycles(id),
  report_date date not null,
  yellow_colonies numeric(14,2) not null check (yellow_colonies >= 0),
  green_colonies numeric(14,2) not null check (green_colonies >= 0),
  total_vibrio_count numeric(15,2) generated always as
    (yellow_colonies + green_colonies) stored,
  total_bacteria_count numeric(14,2) not null check (total_bacteria_count >= 0),
  notes text not null default '' check (char_length(notes) <= 200),
  entered_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create function public.validate_vibrio_report()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_pond public.ponds;
  v_cycle public.pond_crop_cycles;
  v_today date;
begin
  select * into v_pond from public.ponds where id = new.pond_id for share;
  if not found or not public.can_write_pond(v_pond.id)
      or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  select * into v_cycle from public.pond_crop_cycles
    where pond_id = v_pond.id and closed_at is null;
  if not found or v_pond.status <> 'ACTIVE' then
    raise exception 'Start a cycle before adding records';
  end if;
  new.crop_id := v_cycle.id;
  select (now() at time zone timezone)::date into v_today
    from public.farms where id = v_pond.farm_id;
  if new.report_date < v_cycle.stocking_date or new.report_date > v_today then
    raise exception 'Choose a date during the active cycle';
  end if;
  return new;
end $$;

create trigger validate_vibrio_report
  before insert on public.pond_vibrio_reports
  for each row execute function public.validate_vibrio_report();

create index pond_vibrio_reports_pond_created_idx
  on public.pond_vibrio_reports(pond_id, created_at desc);
alter table public.pond_vibrio_reports enable row level security;
revoke all on public.pond_vibrio_reports from anon, authenticated;
grant select, insert on public.pond_vibrio_reports to authenticated;
create policy vibrio_read on public.pond_vibrio_reports
  for select to authenticated
  using (public.can_access_pond(pond_id) or public.is_platform_admin());
create policy vibrio_insert on public.pond_vibrio_reports
  for insert to authenticated
  with check (public.can_write_pond(pond_id) and entered_by = auth.uid());
revoke all on function public.validate_vibrio_report() from public, anon, authenticated;

notify pgrst, 'reload schema';
