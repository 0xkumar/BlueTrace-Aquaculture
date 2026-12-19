-- Physical pond identities persist across closed and running crops.
-- Existing duplicate test rows are preserved; no historical data is rewritten.
begin;
set local lock_timeout = '5s';

-- Existing-destination nursery shifts must already reuse their selected ID.
-- Refuse an incomplete backend upgrade instead of silently breaking that flow.
do $$ begin
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='shift_nursery_crop'
      and p.prosrc ~ 'v_destination_pond_id\s*:=\s*p_destination_pond_id'
  ) then
    raise exception 'Apply the nursery transfer integrity upgrade before installing pond identity protection';
  end if;
end $$;

-- The old active-only name rule allowed Create Pond to duplicate a closed
-- physical pond. Keep that rule for legacy active conflicts, and add an
-- all-status check for new identities and actual farm/name changes.
create index if not exists ponds_farm_normalized_identity_lookup
  on public.ponds(farm_id,lower(btrim(name)));

create or replace function public.prevent_duplicate_pond_identity()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if new.farm_id = old.farm_id
       and lower(btrim(new.name)) is not distinct from lower(btrim(old.name)) then
      return new;
    end if;
  end if;
  if nullif(btrim(new.name), '') is null then
    raise exception 'Enter a pond name' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(
    hashtextextended(new.farm_id::text || ':' || lower(btrim(new.name)), 0)
  );
  if exists (
    select 1 from public.ponds p
    where p.farm_id = new.farm_id and p.id <> new.id
      and lower(btrim(p.name)) = lower(btrim(new.name))
  ) then
    raise exception 'A pond with this name already exists in this farm. Use the existing pond or choose a different name.'
      using errcode = '23505', constraint = 'ponds_persistent_farm_name_key';
  end if;
  return new;
end $$;
revoke all on function public.prevent_duplicate_pond_identity()
  from public, anon, authenticated;
drop trigger if exists prevent_duplicate_pond_identity on public.ponds;
create trigger prevent_duplicate_pond_identity
  before insert or update of farm_id, name on public.ponds
  for each row execute function public.prevent_duplicate_pond_identity();

notify pgrst, 'reload schema';
commit;
select 'SUCCESS: Pond identity protection is ready. Existing test records were not changed.' as status;
