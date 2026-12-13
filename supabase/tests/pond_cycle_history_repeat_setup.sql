\set ON_ERROR_STOP on
-- Simulate a later catalog correction after the history upgrade.
update public.feed_products set brand='Renamed catalog brand',product_name='Renamed catalog item'
where id='af600000-0000-0000-0000-000000000001';
