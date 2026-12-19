-- BlueTrace pending update 02/06: Application timestamps.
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
 FOR item IN SELECT key,value FROM jsonb_each('{"set_pond_application_recorded_at()":["4fa4ed9eee8cdb20773ba8c619b784c1",null]}'::jsonb) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;

-- Server time applies to new records; historical timestamps are preserved.

ALTER TABLE public.pond_application_entries ALTER COLUMN application_date SET DEFAULT now();

CREATE OR REPLACE FUNCTION public.set_pond_application_recorded_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  new.application_date := now();
  return new;
end;
$function$
;
REVOKE ALL ON FUNCTION public.set_pond_application_recorded_at() FROM PUBLIC,anon,authenticated;

DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.pond_application_entries'::regclass AND t.tgname='require_stocking_for_application' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER require_stocking_for_application BEFORE INSERT ON public.pond_application_entries FOR EACH ROW EXECUTE FUNCTION require_stocked_pond_operation()",null,"CREATE TRIGGER require_stocking_for_application BEFORE INSERT OR UPDATE ON public.pond_application_entries FOR EACH ROW EXECUTE FUNCTION require_stocked_pond_operation()"]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.pond_application_entries.require_stocking_for_application. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "require_stocking_for_application" ON "public"."pond_application_entries";
CREATE TRIGGER require_stocking_for_application BEFORE INSERT ON public.pond_application_entries FOR EACH ROW EXECUTE FUNCTION require_stocked_pond_operation();
DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid='public.pond_application_entries'::regclass AND t.tgname='set_pond_application_recorded_at' AND NOT t.tgisinternal;
 IF NOT '["CREATE TRIGGER set_pond_application_recorded_at BEFORE INSERT ON public.pond_application_entries FOR EACH ROW EXECUTE FUNCTION set_pond_application_recorded_at()",null]'::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: public.pond_application_entries.set_pond_application_recorded_at. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS "set_pond_application_recorded_at" ON "public"."pond_application_entries";
CREATE TRIGGER set_pond_application_recorded_at BEFORE INSERT ON public.pond_application_entries FOR EACH ROW EXECUTE FUNCTION set_pond_application_recorded_at();

NOTIFY pgrst,'reload schema';
COMMIT;
SELECT 'SUCCESS 02/06: Application timestamps updated. Existing records preserved.' AS result;
