-- Calendar reporting reads each dated expense once, independently of batch/cycle windows.
-- PL allocation expenses already include landed transport. Purchases and nursery
-- cost reallocations are not additional pond expenditure.
create index if not exists feed_monthly_pond_date_idx on public.pond_feed_entries(pond_id,feed_date);
create index if not exists application_monthly_pond_date_idx on public.pond_application_entries(pond_id,treatment_date);
create index if not exists expense_monthly_pond_date_idx on public.manual_expenses(pond_id,expense_date);

create or replace function public.get_store_monthly_consumption(
 p_farm_id uuid,p_month date default null,p_pond_id uuid default null
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare tz text; selected date; today_month date; permitted uuid[]; financial boolean; limited boolean;
begin
 if not public.is_farm_member(p_farm_id) then
  raise exception 'Farm access not granted' using errcode='42501';
 end if;
 select f.timezone into tz from public.farms f where f.id=p_farm_id;
 today_month:=date_trunc('month',now() at time zone tz)::date;
 selected:=date_trunc('month',coalesce(p_month,today_month))::date;
 select coalesce(array_agg(p.id) filter(where public.can_view_pond_financials(p.id)),array[]::uuid[]),
  coalesce(bool_or(not public.can_view_pond_financials(p.id)),false)
 into permitted,limited from public.ponds p where p.farm_id=p_farm_id;
 financial:=cardinality(permitted)>0 or public.owns_inventory_farm(p_farm_id);
 if p_pond_id is not null and not (p_pond_id=any(permitted)) then
  raise exception 'Financial access not granted' using errcode='42501';
 end if;
 return (
 with records as materialized (
  select 'feed:'||e.id as id,e.pond_id,e.feed_date as date,'Feed'::text category,
   coalesce(l.display_name_snapshot,ip.name,fp.brand||' '||fp.product_name,'Feed') description,
   case when e.inventory_product_id is not null then e.cost_snapshot end amount,
   e.quantity_kg quantity,'kg'::text unit,
   e.inventory_product_id is null or e.cost_snapshot is null has_unpriced
  from public.pond_feed_entries e
  left join public.inventory_products ip on ip.id=e.inventory_product_id
  left join public.feed_products fp on fp.id=e.feed_product_id
  left join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
  where e.pond_id=any(permitted) and e.feed_date>=selected and e.feed_date<(selected+interval '1 month')::date
  union all
  select 'application:'||e.id,e.pond_id,coalesce(e.treatment_date,(e.application_date at time zone tz)::date),
   coalesce(l.category_snapshot,e.preparation_category_snapshot,ip.category,'Other'),
   e.display_name_snapshot,
   case when e.inventory_product_id is not null and e.currency='INR' then e.amount end,
   e.quantity,e.unit,e.inventory_product_id is null or e.amount is null or e.currency<>'INR'
  from public.pond_application_entries e
  left join public.inventory_products ip on ip.id=e.inventory_product_id
  left join public.pond_cycle_record_links l on l.source_table='pond_application_entries' and l.record_id=e.id::text
  where e.pond_id=any(permitted)
   and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)>=selected
   and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)<(selected+interval '1 month')::date
  union all
  select 'expense:'||e.id,e.pond_id,e.expense_date,
   case when lower(e.category) like '%transport%' then 'Transportation'
    when lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%' or lower(e.category) like '%postlarv%' then 'PL'
    else 'Other expenses' end,
   coalesce(nullif(e.description,''),e.daily_input_type,e.category),
   case when e.currency='INR' then e.amount end,null::numeric,null::text,e.currency<>'INR'
  from public.manual_expenses e where e.pond_id=any(permitted)
   and e.expense_date>=selected and e.expense_date<(selected+interval '1 month')::date
 ), monthly as materialized (
  select r.*,p.name pond_name from records r join public.ponds p on p.id=r.pond_id
  where r.date>=selected and r.date<(selected+interval '1 month')::date
 ), pond_totals as (
  select pond_id,pond_name,coalesce(sum(amount),0) total_cost,count(*) entry_count,bool_or(has_unpriced) has_unpriced
  from monthly group by pond_id,pond_name
 ), months as (
  select distinct date_trunc('month',e.feed_date)::date as month_start from public.pond_feed_entries e where e.pond_id=any(permitted)
  union select distinct date_trunc('month',coalesce(e.treatment_date,(e.application_date at time zone tz)::date))::date from public.pond_application_entries e where e.pond_id=any(permitted)
  union select distinct date_trunc('month',e.expense_date)::date from public.manual_expenses e where e.pond_id=any(permitted)
  union select selected union select today_month
 )
 select jsonb_build_object('month',selected,'months',(select jsonb_agg(month_start order by month_start desc) from months),
  'can_view_financials',financial,'partial_access',limited,
  'ponds',coalesce((select jsonb_agg(to_jsonb(t) order by pond_name,pond_id) from pond_totals t),'[]'::jsonb),
  'entries',case when p_pond_id is null then '[]'::jsonb else coalesce(
   (select jsonb_agg(to_jsonb(m) order by date desc,id) from monthly m where m.pond_id=p_pond_id),'[]'::jsonb) end)
 );
end $$;
revoke all on function public.get_store_monthly_consumption(uuid,date,uuid) from public,anon;
grant execute on function public.get_store_monthly_consumption(uuid,date,uuid) to authenticated;
notify pgrst,'reload schema';
