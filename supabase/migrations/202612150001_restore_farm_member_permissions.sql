-- Repair the missing column that prevents Farm overview and Profile loading.
-- Run the complete file in the affected project's Supabase SQL Editor.
-- Existing functions, RLS policies and pond assignments are retained.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $repair$
begin
  -- Only initialize permissions when the column is absent. Running this file
  -- again must preserve permission changes made after the initial repair.
  if not exists (
    select 1 from pg_catalog.pg_attribute
    where attrelid = 'public.farm_members'::regclass
      and attname = 'default_permission_level'
      and attnum > 0 and not attisdropped
  ) then
    alter table public.farm_members
      add column default_permission_level text not null default 'WRITE'
      constraint farm_members_default_permission_level_check
      check (default_permission_level in ('READ', 'WRITE'));

    -- Match the original permission migration: restore READ/WRITE from each
    -- member's latest claimed invitation within that same farm.
    with latest as (
      select distinct on (farm_id, claimed_by)
        farm_id, claimed_by, permission_level
      from public.farm_invitations
      where status = 'CLAIMED' and claimed_by is not null
      order by farm_id, claimed_by,
        claimed_at desc nulls last, created_at desc, id desc
    )
    update public.farm_members as member
      set default_permission_level = latest.permission_level
    from latest
    where latest.farm_id = member.farm_id
      and latest.claimed_by = member.user_id;
  else
    raise notice 'Permission column already exists; existing values retained.';
  end if;
end
$repair$;

-- Limit the added API privilege to reading this field as a signed-in user.
grant select (default_permission_level) on public.farm_members to authenticated;
notify pgrst, 'reload schema';
commit;

select 'Farm member permission repair complete' as result;
