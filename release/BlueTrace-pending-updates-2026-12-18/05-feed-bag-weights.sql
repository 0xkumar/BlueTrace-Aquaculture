-- BlueTrace pending update 05/06: Feed bag weights.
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

-- Replace only the two verified versions of this rule. Keep stock, costs,
-- receipts and product definitions intact; invalid existing data rolls back.
DO $feed_rule$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
 WHERE conrelid='public.inventory_products'::regclass AND conname='store_feed_identity';
 IF present IS DISTINCT FROM 'CHECK (category <> ''Feed''::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''''::text) IS NOT NULL) AND unit = ''kg''::text AND package_weight IS NOT NULL AND package_weight > 0::numeric AND package_weight <= 999999999::numeric AND package_weight = round(package_weight, 3))' AND present IS DISTINCT FROM 'CHECK (category <> ''Feed''::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''''::text) IS NOT NULL) AND unit = ''kg''::text AND (package_weight = ANY (ARRAY[10::numeric, 15::numeric, 20::numeric, 25::numeric])))' THEN
  RAISE EXCEPTION 'Unexpected Feed bag-weight rule. No changes were made.';
 END IF;
 IF present='CHECK (category <> ''Feed''::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''''::text) IS NOT NULL) AND unit = ''kg''::text AND (package_weight = ANY (ARRAY[10::numeric, 15::numeric, 20::numeric, 25::numeric])))' THEN
  ALTER TABLE public.inventory_products DROP CONSTRAINT store_feed_identity;
  ALTER TABLE public.inventory_products ADD CONSTRAINT store_feed_identity CHECK (category <> 'Feed'::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''::text) IS NOT NULL) AND unit = 'kg'::text AND package_weight IS NOT NULL AND package_weight > 0::numeric AND package_weight <= 999999999::numeric AND package_weight = round(package_weight, 3));
 END IF;
END $feed_rule$;

NOTIFY pgrst,'reload schema';
COMMIT;
SELECT 'SUCCESS 05/06: Feed bag weights updated. Existing records preserved.' AS result;
