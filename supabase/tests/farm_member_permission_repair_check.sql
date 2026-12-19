\set ON_ERROR_STOP on
select permission_repair_test.assert(
 (select default_permission_level='READ' from public.farm_members where id='bf300000-0000-0000-0000-000000000001'),
 'latest claimed READ invitation restored');
select permission_repair_test.assert(
 (select default_permission_level='WRITE' from public.farm_members where id='bf300000-0000-0000-0000-000000000002'),
 'same user retains independent WRITE permission in second farm');
select permission_repair_test.assert(
 (select default_permission_level='WRITE' from public.farm_members where id='bf300000-0000-0000-0000-000000000003'),
 'legacy member keeps original migration default');
select permission_repair_test.assert(
 not exists(select id,to_jsonb(m)-'default_permission_level'-'updated_at' from public.farm_members m
            except select id,data from permission_repair_test.members_before)
 and not exists(select id,data from permission_repair_test.members_before
                except select id,to_jsonb(m)-'default_permission_level'-'updated_at' from public.farm_members m),
 'membership identity, roles and status unchanged');
select permission_repair_test.assert(
 not exists(select * from public.farm_member_pond_access except select * from permission_repair_test.access_before)
 and not exists(select * from permission_repair_test.access_before except select * from public.farm_member_pond_access),
 'pond assignments unchanged');
select permission_repair_test.assert(
 not exists(select 1 from permission_repair_test.functions_before f where pg_get_functiondef(f.oid)<>f.definition),
 'existing database functions unchanged');
select permission_repair_test.assert(
 not exists(select * from pg_policies where schemaname='public' except select * from permission_repair_test.policies_before)
 and not exists(select * from permission_repair_test.policies_before except select * from pg_policies where schemaname='public'),
 'RLS policies unchanged');
select permission_repair_test.assert(
 has_column_privilege('authenticated','public.farm_members','default_permission_level','SELECT')
 and not has_column_privilege('anon','public.farm_members','default_permission_level','SELECT'),
 'new column readable only through intended authenticated grants');
do $$ begin
 begin
  update public.farm_members set default_permission_level='INVALID' where id='bf300000-0000-0000-0000-000000000003';
  raise exception 'FAILED: invalid permission accepted';
 exception when check_violation then null; end;
 begin
  update public.farm_members set default_permission_level=null where id='bf300000-0000-0000-0000-000000000003';
  raise exception 'FAILED: null permission accepted';
 exception when not_null_violation then null; end;
end $$;

select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000002',false);
select permission_repair_test.assert(
 public.can_access_pond('bf400000-0000-0000-0000-000000000001')
 and not public.can_write_pond('bf400000-0000-0000-0000-000000000001')
 and not public.can_access_pond('bf400000-0000-0000-0000-000000000002'),
 'selected-pond read-only scope retained');
set role authenticated;
select f.id,f.name,f.location_text,f.owner_user_id,m.user_id,m.role,m.status,m.default_permission_level
 from public.farms f left join public.farm_members m on m.farm_id=f.id
 where f.archived_at is null order by f.name;
select full_name from public.profiles where id=auth.uid();
select public.get_farm_overview_inputs('bf200000-0000-0000-0000-000000000001');
reset role;

-- A later permission edit must survive reapplying the repair.
update public.farm_members set default_permission_level='READ'
 where id='bf300000-0000-0000-0000-000000000002';
