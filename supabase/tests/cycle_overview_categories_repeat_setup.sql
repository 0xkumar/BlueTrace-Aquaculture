\set ON_ERROR_STOP on
-- The next migration/release reruns must retain the captured old category.
update public.inventory_products set category='Chemicals'
 where id='ef500000-0000-0000-0000-000000000001';
