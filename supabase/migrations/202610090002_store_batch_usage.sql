-- Batch membership is the month selected for a crop, independently of stocking
-- and activity dates. Keep historical crops without a selected month visible.
begin;

-- Nursery destinations inherit the source crop's selected batch. The existing
-- nursery RPC creates the destination before inserting its transfer event.
create or replace function public.inherit_nursery_batch()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_batch date;
begin
  select batch_month into v_batch from public.pond_crop_cycles
    where id=new.source_crop_id;
  update public.pond_crop_cycles set batch_month=v_batch
    where id=new.destination_crop_id and batch_month is null;
  update public.ponds p set batch_month=c.batch_month
    from public.pond_crop_cycles c
    where c.id=new.destination_crop_id and p.id=c.pond_id and c.closed_at is null;
  return new;
end $$;
revoke all on function public.inherit_nursery_batch() from public,anon,authenticated;
drop trigger if exists nursery_batch_inheritance on public.pond_nursery_transfers;
create trigger nursery_batch_inheritance after insert on public.pond_nursery_transfers
  for each row execute function public.inherit_nursery_batch();

-- Restore missing batch labels on prior nursery transfers, including chains.
-- Never infer a batch from a date or overwrite a farmer-selected month.
with recursive inherited(id,batch_month) as (
  select id,batch_month from public.pond_crop_cycles where batch_month is not null
  union
  select t.destination_crop_id,i.batch_month from inherited i
    join public.pond_nursery_transfers t on t.source_crop_id=i.id
    join public.pond_crop_cycles c on c.id=t.destination_crop_id
    where c.batch_month is null
)
update public.pond_crop_cycles c set batch_month=i.batch_month
  from inherited i where c.id=i.id and c.batch_month is null;
update public.ponds p set batch_month=c.batch_month
  from public.pond_crop_cycles c
  where c.pond_id=p.id and c.closed_at is null
    and p.batch_month is distinct from c.batch_month;

create or replace function public.get_store_batch_usage(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  c record;
  report jsonb;
  result jsonb := '[]'::jsonb;
  v_cost numeric;
  v_revenue numeric;
  v_overlap boolean;
  v_unpriced_harvest boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  for c in
    select crop.*,p.name pond_name,f.timezone
      from public.pond_crop_cycles crop
      join public.ponds p on p.id=crop.pond_id
      join public.farms f on f.id=p.farm_id
      where p.farm_id=p_farm and public.can_view_pond_financials(p.id)
      order by crop.batch_month desc nulls last,p.name,crop.stocking_date,crop.id
  loop
    -- Use precisely the same recorded costs as the cycle detail page, including
    -- manual costs and signed nursery allocations. No estimated allowance.
    report := public.get_store_crop_report(c.id);
    select coalesce(sum((r->>'cost')::numeric),0) into v_cost
      from jsonb_array_elements(report->'rows') r;
    select v_cost+coalesce(sum(value::numeric),0) into v_cost
      from jsonb_each_text(report->'expenses');
    select v_cost+coalesce(sum(value::numeric),0) into v_cost
      from jsonb_each_text(report->'transfers');

    -- Quick Input harvests already identify their crop. Completed buyer harvests
    -- use this crop's dates. Follow the existing pond history overlap policy:
    -- keep Quick Input revenue on dates present in both sources and flag review.
    select coalesce(sum(h.total_price),0),coalesce(bool_or(h.total_price is null),false)
      into v_revenue,v_unpriced_harvest
      from public.pond_harvest_records h where h.crop_id=c.id;
    select exists(
      select 1 from public.harvests h
      where h.pond_id=c.pond_id and h.status='COMPLETED'
        and h.harvest_date>=c.stocking_date
        and h.harvest_date<=(report->>'end_date')::date
        and exists(select 1 from public.pond_harvest_records q
          where q.crop_id=c.id and q.harvest_date=h.harvest_date)
    ) into v_overlap;
    select v_revenue+coalesce(sum(f.revenue),0) into v_revenue
      from public.harvests h join public.harvest_finalizations f on f.harvest_id=h.id
      where h.pond_id=c.pond_id and h.status='COMPLETED'
        and h.harvest_date>=c.stocking_date
        and h.harvest_date<=(report->>'end_date')::date
        and not exists(select 1 from public.pond_harvest_records q
          where q.crop_id=c.id and q.harvest_date=h.harvest_date);

    result := result || jsonb_build_array(jsonb_build_object(
      'id',c.id,'pond_id',c.pond_id,'pond_name',c.pond_name,
      'stocking_date',c.stocking_date,'closed_at',c.closed_at,
      'batch_month',c.batch_month,'total_cost',round(v_cost,2),
      'revenue',round(v_revenue,2),
      'has_unpriced',exists(select 1 from jsonb_array_elements(report->'rows') r
        where r->>'cost' is null or coalesce((r->>'has_unpriced')::boolean,false)),
      'has_unpriced_harvest',v_unpriced_harvest,
      'has_overlapping_harvests',v_overlap));
  end loop;
  return result;
end $$;
revoke all on function public.get_store_batch_usage(uuid) from public,anon,authenticated;
grant execute on function public.get_store_batch_usage(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
