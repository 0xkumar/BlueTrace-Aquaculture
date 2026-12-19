-- Read-only schema inventory for choosing the correct combined upgrade.
-- Reads definitions only: no farm, profile, pond, purchase or activity rows.
begin read only;
set local statement_timeout = '30s';
with table_shapes as (
 select c.relname,
  md5(string_agg(concat_ws('|',a.attname,format_type(a.atttypid,a.atttypmod),
    a.attnotnull::text,coalesce(pg_get_expr(d.adbin,d.adrelid),'')),';' order by a.attnum)) shape_hash,
  string_agg(a.attname,',' order by a.attnum) columns
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
 left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum
 where n.nspname='public' and c.relkind in ('r','p')
 group by c.relname
), app_functions as (
 select format('%I(%s)',p.proname,pg_get_function_identity_arguments(p.oid)) signature,
  md5(concat_ws('|',p.prosrc,pg_get_function_arguments(p.oid),
   pg_get_function_result(p.oid),p.prosecdef::text,p.provolatile::text,
   array_to_string(p.proconfig,','))) definition_hash
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prokind in ('f','p')
 and not exists(select 1 from pg_depend d where d.classid='pg_proc'::regclass
   and d.objid=p.oid and d.deptype='e')
), trigger_shapes as (
 select n.nspname||'.'||c.relname||'.'||t.tgname name,
  md5(pg_get_triggerdef(t.oid)||'|'||t.tgenabled::text) definition_hash
 from pg_trigger t join pg_class c on c.oid=t.tgrelid
 join pg_namespace n on n.oid=c.relnamespace
 where not t.tgisinternal and n.nspname in ('public','auth')
)
select jsonb_build_object(
 'report_version',1,
 'database_version',current_setting('server_version'),
 'tables',coalesce((select jsonb_object_agg(relname,
   jsonb_build_object('hash',shape_hash,'columns',columns)) from table_shapes),'{}'::jsonb),
 'functions',coalesce((select jsonb_object_agg(signature,definition_hash) from app_functions),'{}'::jsonb),
 'triggers',coalesce((select jsonb_object_agg(name,definition_hash) from trigger_shapes),'{}'::jsonb),
 'extensions',coalesce((select jsonb_object_agg(e.extname,jsonb_build_object(
   'schema',n.nspname,'version',e.extversion))
   from pg_extension e join pg_namespace n on n.oid=e.extnamespace),'{}'::jsonb),
 'migration_history_table_present',to_regclass('supabase_migrations.schema_migrations') is not null
) as diagnostic;
commit;
