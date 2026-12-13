-- Disposable local-test fixture: reproduce the pre-1.6.3 stage functions.
-- This file is not part of the downloadable database update.
do $$
declare
  v_proc regprocedure;
  v_ddl text;
begin
  foreach v_proc in array array[
    'public.refresh_feed_derived_biomass(uuid)'::regprocedure,
    'public.pond_insights_selected_snapshot(uuid)'::regprocedure
  ] loop
    v_ddl := pg_get_functiondef(v_proc);
    if position('doc<=45' in v_ddl) = 0 then
      raise exception 'Expected the installed DOC stage before combined-upgrade fixture';
    end if;
    execute replace(v_ddl, 'doc<=45', 'doc<=44');
  end loop;
end $$;
