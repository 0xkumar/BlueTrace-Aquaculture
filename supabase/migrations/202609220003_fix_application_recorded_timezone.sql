-- Older mobile builds sent an India-local wall time without an offset. Postgres
-- interpreted it as UTC, making evening applications appear on the next day
-- when read back in IST. created_at is server-generated and is the reliable
-- instant for these immediately-recorded operational entries.
-- The stocking rule concerns adding a new operational record. Keeping this an
-- INSERT guard also allows audited corrections/migrations of historical rows.
drop trigger if exists require_stocking_for_application on public.pond_application_entries;
create trigger require_stocking_for_application
before insert on public.pond_application_entries
for each row execute function public.require_stocked_pond_operation();

update public.pond_application_entries
set application_date = created_at
where application_date - created_at between interval '5 hours' and interval '6 hours';

-- Application records are always recorded for the moment they are submitted.
-- Server time avoids device timezone/clock ambiguity and protects old clients.
alter table public.pond_application_entries
  alter column application_date set default now();

create or replace function public.set_pond_application_recorded_at()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.application_date := now();
  return new;
end;
$$;

drop trigger if exists set_pond_application_recorded_at on public.pond_application_entries;
create trigger set_pond_application_recorded_at
before insert on public.pond_application_entries
for each row execute function public.set_pond_application_recorded_at();

revoke all on function public.set_pond_application_recorded_at() from public, anon, authenticated;
