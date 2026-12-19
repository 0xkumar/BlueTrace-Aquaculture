-- BlueTrace pending update 03/06: Saved Report filters.
-- Existing project only: run files 01 through 06 in order. Safe to reapply.
-- Changes database definitions/permissions only. No business rows are reset,
-- deleted, merged or rewritten; Auth accounts and other farms are preserved.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='120s';
SET LOCAL search_path=public,extensions;
DO $serialize$ BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('bluetrace:database-consolidation:2026-12-18',0));
END $serialize$;
-- Retain the already-installed pond identity and reset protections.
DO $functions$
DECLARE item record; found_oid oid; actual text;
BEGIN
 FOR item IN SELECT key,value FROM jsonb_each('{"prevent_duplicate_pond_identity()":["197d62ff0f3045e5b14031c53d3ffb7d"],"capture_pond_activity()":["08a20cf967894813af0728195fced9e8"],"guard_reset_workspace_write()":["3bf5cd20109e7770b6c08d4e0d2ba581"],"reset_farm_data(uuid,uuid,text)":["883a777b81c176aa808ad504653469a0"]}'::jsonb) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;

DO $functions$
DECLARE item record; found_oid oid; actual text;
BEGIN
 FOR item IN SELECT key,value FROM jsonb_each('{"save_farmer_report_selection_with_filters(uuid,text,uuid[],jsonb,uuid)":["18cb1df4fdfce86c2379d98a0019586a",null]}'::jsonb) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;

ALTER TABLE public.farmer_report_selections ADD COLUMN IF NOT EXISTS filters jsonb;

CREATE OR REPLACE FUNCTION public.save_farmer_report_selection_with_filters(p_farm uuid, p_name text, p_cycle_ids uuid[], p_filters jsonb, p_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_saved jsonb;
  v_row public.farmer_report_selections;
  v_key text;
  v_date date;
begin
  if jsonb_typeof(p_filters) is distinct from 'object' or octet_length(p_filters::text) > 131072 then
    raise exception 'Invalid report filters.' using errcode = '22023';
  end if;
  foreach v_key in array array['blocks','ponds'] loop
    if jsonb_typeof(p_filters->v_key) is distinct from 'array' then
      raise exception 'Invalid report filter choices.' using errcode = '22023';
    end if;
    if exists(select 1 from jsonb_array_elements(p_filters->v_key) item where jsonb_typeof(item) <> 'string') then
      raise exception 'Invalid report filter choices.' using errcode = '22023';
    end if;
  end loop;
  foreach v_key in array array['from','to'] loop
    if coalesce(p_filters->v_key, 'null'::jsonb) <> 'null'::jsonb then
      if jsonb_typeof(p_filters->v_key) <> 'string' or (p_filters->>v_key) !~ '^\d{4}-\d{2}-\d{2}$' then
        raise exception 'Invalid report filter date.' using errcode = '22023';
      end if;
      begin v_date := (p_filters->>v_key)::date;
      exception when invalid_datetime_format or datetime_field_overflow then
        raise exception 'Invalid report filter date.' using errcode = '22023';
      end;
    end if;
  end loop;
  if (p_filters->>'from')::date > (p_filters->>'to')::date then
    raise exception 'The From date must be on or before the To date.' using errcode = '22023';
  end if;
  if jsonb_typeof(p_filters->'search') is distinct from 'string' or char_length(p_filters->>'search') > 1000 then
    raise exception 'Invalid report search.' using errcode = '22023';
  end if;
  -- The existing function checks farm membership, ownership and cycle access.
  -- Its row lock remains held while the same transaction writes the filters.
  v_saved := public.save_farmer_report_selection(p_farm, p_name, p_cycle_ids, p_id);
  update public.farmer_report_selections set filters = p_filters
    where id = (v_saved->>'id')::uuid and farm_id = p_farm and owner_user_id = auth.uid()
    returning * into v_row;
  return to_jsonb(v_row);
end $function$
;
REVOKE ALL ON FUNCTION public.save_farmer_report_selection_with_filters(uuid,text,uuid[],jsonb,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.save_farmer_report_selection_with_filters(uuid,text,uuid[],jsonb,uuid) TO authenticated;



DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid='public.farmer_report_selections'::regclass AND conname='farmer_report_filters_object';
 IF present IS NULL THEN
  ALTER TABLE public."farmer_report_selections" ADD CONSTRAINT "farmer_report_filters_object" CHECK (filters IS NULL OR jsonb_typeof(filters) = 'object'::text AND octet_length(filters::text) <= 131072);
 ELSIF present<>'CHECK (filters IS NULL OR jsonb_typeof(filters) = ''object''::text AND octet_length(filters::text) <= 131072)' THEN
  RAISE EXCEPTION 'Unexpected constraint version: farmer_report_selections.farmer_report_filters_object. No changes in this file were committed.';
 END IF;
END $constraint$;

NOTIFY pgrst,'reload schema';
COMMIT;
SELECT 'SUCCESS 03/06: Saved Report filters updated. Existing records preserved.' AS result;
