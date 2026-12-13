\set ON_ERROR_STOP on
-- This runs only in the disposable local database, after modern-schema tests.
alter table public.farm_members drop column default_permission_level;
-- Confirm the exact reported SQL would fail on this table shape.
do $$ begin
 begin
   execute 'select m.default_permission_level from public.farm_members m limit 1';
   raise exception 'FAILED: legacy table still has default_permission_level';
 exception when undefined_column then null;
 end;
end $$;
