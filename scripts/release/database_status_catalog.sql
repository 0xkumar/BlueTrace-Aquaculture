-- Metadata only. Does not execute application functions or read app records.
with relations as (
 select c.* from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind in ('r','p')
), columns as (
 select c.oid,jsonb_object_agg(a.attname,jsonb_build_object(
  'type',format_type(a.atttypid,a.atttypmod),'not_null',a.attnotnull,
  'default',pg_get_expr(d.adbin,d.adrelid),'identity',a.attidentity,'generated',a.attgenerated,
  'grants',(select jsonb_object_agg(r.name||'/'||v.name,
   has_column_privilege(r.name,c.oid,a.attnum,v.name))
   from (values ('anon'),('authenticated')) r(name)
   cross join (values ('SELECT'),('INSERT'),('UPDATE'),('REFERENCES')) v(name)))) value
 from relations c join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
 left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum group by c.oid
), table_objects as (
 select 'tables' section,c.relname::text name,jsonb_build_object(
  'rls',c.relrowsecurity,'force_rls',c.relforcerowsecurity,'columns',a.value,
  'grants',(select jsonb_object_agg(r.name||'/'||v.name,has_table_privilege(r.name,c.oid,v.name))
   from (values ('anon'),('authenticated')) r(name)
   cross join (values ('SELECT'),('INSERT'),('UPDATE'),('DELETE'),('TRUNCATE'),('REFERENCES'),('TRIGGER')) v(name))) value
 from relations c join columns a on a.oid=c.oid
), function_objects as (
 select 'functions' section,format('%I(%s)',p.proname,pg_get_function_identity_arguments(p.oid)) name,
 jsonb_build_object('definition',md5(concat_ws('|',p.prosrc,pg_get_function_arguments(p.oid),
  pg_get_function_result(p.oid),p.prosecdef::text,p.provolatile::text,array_to_string(p.proconfig,','))),
  'public_execute',exists(select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
   where a.grantee=0 and a.privilege_type='EXECUTE'),
  'anon_execute',has_function_privilege('anon',p.oid,'EXECUTE'),
  'authenticated_execute',has_function_privilege('authenticated',p.oid,'EXECUTE')) value
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prokind in ('f','p')
 and not exists(select 1 from pg_depend d where d.classid='pg_proc'::regclass and d.objid=p.oid and d.deptype='e')
), constraint_objects as (
 select 'constraints' section,c.relname::text name,
 coalesce(jsonb_object_agg(co.conname,jsonb_build_object('definition',pg_get_constraintdef(co.oid,true),
  'validated',co.convalidated)) filter(where co.oid is not null),'{}'::jsonb) value
 from relations c left join pg_constraint co on co.conrelid=c.oid group by c.relname
), trigger_objects as (
 select 'triggers' section,n.nspname||'.'||c.relname name,
 jsonb_object_agg(t.tgname,jsonb_build_object('definition',pg_get_triggerdef(t.oid),'enabled',t.tgenabled)) value
 from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
 where not t.tgisinternal and n.nspname in ('public','auth') group by n.nspname,c.relname
), index_objects as (
 select 'indexes' section,tablename::text name,jsonb_object_agg(indexname,indexdef) value
 from pg_indexes where schemaname='public' group by tablename
), policy_objects as (
 select 'policies' section,schemaname||'.'||tablename name,
 jsonb_object_agg(policyname,jsonb_build_object('permissive',permissive,
  'roles',roles,'command',cmd,'using',qual,'check',with_check)) value
 from pg_policies where schemaname in ('public','storage') group by schemaname,tablename
), enum_objects as (
 select 'enums' section,t.typname::text name,jsonb_agg(e.enumlabel order by e.enumsortorder) value
 from pg_type t join pg_namespace n on n.oid=t.typnamespace join pg_enum e on e.enumtypid=t.oid
 where n.nspname='public' group by t.typname
), objects as (
 select * from table_objects union all select * from function_objects
 union all select * from constraint_objects union all select * from trigger_objects
 union all select * from index_objects union all select * from policy_objects union all select * from enum_objects
), fingerprints as (
 select section,name,md5(value::text) hash from objects
)
select section,name,hash from fingerprints;
