import { authenticatedClient, json, options, privilegedClient } from '../_shared/http.ts';

// Calculation orchestration intentionally fails closed when no approved feed rule exists.
// This function stores its full input provenance in calculation_payload_json.
Deno.serve(async (req: Request) => {
  const preflight=options(req); if(preflight) return preflight;
  if(req.method!=='POST') return json({error:'Method not allowed'},405);
  try {
    const {client}=await authenticatedClient(req); const {pondId}=await req.json();
    const {data:settings}=await client.from('platform_settings').select('max_count_age_days,feed_average_days').eq('id',true).single();
    const maxCountAgeDays=Number(settings?.max_count_age_days??8);
    const feedWindowDays=Number(settings?.feed_average_days??3);
    const {data:pond,error:pondError}=await client.from('ponds').select('id,species,stocking_date,total_stocked_pl,initial_survival_percent').eq('id',pondId).single();
    if(pondError) return json({error:pondError.message},404);
    if(!pond.stocking_date || Number(pond.total_stocked_pl)<=0) return json({data:{status:'NOT_STOCKED',message:'Count schedule begins after pond stocking.'}});
    const today=new Date(); const stocked=new Date(`${pond.stocking_date}T00:00:00Z`);
    const doc=Math.floor((Date.UTC(today.getUTCFullYear(),today.getUTCMonth(),today.getUTCDate())-stocked.getTime())/86400000)+1;
    const {data:counts}=await client.from('count_samples').select('id,sample_date,count_value,average_body_weight_g').eq('pond_id',pondId).order('sample_date',{ascending:false}).limit(2);
    if(!counts?.length) {
      if(doc<30) return json({data:{status:'COUNT_NOT_DUE',doc,optionalFromDoc:30,requiredFromDoc:45}});
      if(doc<45) return json({data:{status:'COUNT_OPTIONAL',doc,requiredFromDoc:45}});
      return json({data:{status:'MISSING_COUNT',doc,requiredFromDoc:45}});
    }
    const sample=counts[0]; const ageDays=Math.floor((Date.now()-new Date(sample.sample_date+'T00:00:00Z').getTime())/86400000);
    if(ageDays>maxCountAgeDays && doc>=45) return json({data:{status:'STALE_COUNT',doc,ageDays,maxCountAgeDays}});
    const {data:rule}=await client.from('feed_rules').select('*').eq('species',pond.species).eq('active',true).lte('min_abw_g',sample.average_body_weight_g).gte('max_abw_g',sample.average_body_weight_g).order('version',{ascending:false}).limit(1).maybeSingle();
    if(!rule) return json({data:{status:'RULE_REQUIRED',message:'No approved feed rule covers the current ABW.'}},422);
    const cutoff=new Date(); cutoff.setUTCDate(cutoff.getUTCDate()-feedWindowDays);
    const {data:feeds}=await client.from('pond_feed_entries').select('feed_date,quantity_kg,cost_snapshot').eq('pond_id',pondId).gte('feed_date',cutoff.toISOString().slice(0,10));
    const byDay=new Map<string,number>(); let feedCost=0;
    for(const f of feeds??[]) {byDay.set(f.feed_date,(byDay.get(f.feed_date)??0)+Number(f.quantity_kg)); feedCost+=Number(f.cost_snapshot);}
    const totals=[...byDay.values()]; const averageDailyFeed=totals.length?totals.reduce((a,b)=>a+b,0)/totals.length:null;
    const biomass=averageDailyFeed==null?null:averageDailyFeed/(Number(rule.feed_percent)/100);
    const estimatedPopulation=biomass==null?null:Math.round(biomass/(Number(sample.average_body_weight_g)/1000));
    const payload={countSampleId:sample.id,countDate:sample.sample_date,countAgeDays:ageDays,maxCountAgeDays,feedWindowDays,feedDaysUsed:byDay.size,ruleId:rule.id,ruleVersion:rule.version,feedPercent:rule.feed_percent};
    // The caller-scoped reads above prove pond access. Snapshot writes are kept
    // server-only, so use the privileged server client only for this insert.
    const {data,error}=await privilegedClient().from('pond_metric_snapshots').insert({pond_id:pondId,latest_count_sample_id:sample.id,feed_window_days:feedWindowDays,average_daily_feed_kg:averageDailyFeed,estimated_biomass_kg:biomass,estimated_population:estimatedPopulation,rule_version:rule.version,total_feed_cost:feedCost,calculation_payload_json:payload}).select().single();
    if(error) return json({error:error.message},400); return json({data});
  } catch(e) { if(e instanceof Response) return e; return json({error:e instanceof Error?e.message:'Unexpected error'},500); }
});
