import { rows as demoRows } from './demo-data';
import { createSupabaseServerClient, isSupabaseConfigured } from './supabase/server';

export type RowKey = keyof typeof demoRows;
export type PlatformSettings = {
  maxCountAgeDays: number;
  feedAverageDays: number;
  featureFlags: Record<string, boolean>;
};
export type OverviewData={activeFarms:number;activePonds:number;farmers:number;feedTodayKg:number;staleCounts:number;verifiedBuyers:number;verifiedHatcheries:number;pendingBuyers:number;pendingHatcheries:number;activeDeals:number};
export type ApplicationCatalogRow={id:string;name:string;defaultUnit:string;priority:number;active:boolean};
export type AdminAttentionCounts={pendingBuyerApplications:number;pendingHatcheryApplications:number};

export async function loadAdminAttentionCounts():Promise<AdminAttentionCounts>{
  if(!isSupabaseConfigured())return {pendingBuyerApplications:1,pendingHatcheryApplications:1};
  const db=await createSupabaseServerClient();
  const [buyers,hatcheries]=await Promise.all([
    db.from('buyer_join_requests').select('*',{count:'exact',head:true}).eq('status','PENDING'),
    db.from('hatchery_join_requests').select('*',{count:'exact',head:true}).eq('status','PENDING'),
  ]);
  const error=buyers.error??hatcheries.error;if(error)throw error;
  return {pendingBuyerApplications:buyers.count??0,pendingHatcheryApplications:hatcheries.count??0};
}

export async function loadPlatformSettings(): Promise<PlatformSettings> {
  const fallback = {
    maxCountAgeDays: 8,
    feedAverageDays: 3,
    featureFlags: {buyerMarketplace:true,hatcheries:true,workerAccounts:false,advancedPnl:false},
  };
  if (!isSupabaseConfigured()) return fallback;
  const db = await createSupabaseServerClient();
  const {data, error} = await db.from('platform_settings').select('max_count_age_days,feed_average_days,feature_flags').eq('id', true).single();
  if (error || !data) return fallback;
  return {
    maxCountAgeDays: data.max_count_age_days,
    feedAverageDays: data.feed_average_days,
    featureFlags: {...fallback.featureFlags, ...(data.feature_flags as Record<string, boolean>)},
  };
}
const text=(v:unknown,fallback='—')=>v===null||v===undefined||v===''?fallback:String(v);
const money=(v:unknown)=>v===null||v===undefined?'—':`₹${Number(v).toLocaleString('en-IN',{maximumFractionDigits:2})}`;
const date=(v:unknown)=>v?new Intl.DateTimeFormat('en-IN',{dateStyle:'medium'}).format(new Date(String(v))):'—';

export async function loadOverview():Promise<OverviewData>{
  const empty={activeFarms:0,activePonds:0,farmers:0,feedTodayKg:0,staleCounts:0,verifiedBuyers:0,verifiedHatcheries:0,pendingBuyers:0,pendingHatcheries:0,activeDeals:0};
  if(!isSupabaseConfigured())return empty;
  const db=await createSupabaseServerClient();
  const today=new Date().toISOString().slice(0,10);
  const settings=await loadPlatformSettings();
  const staleBefore=new Date();staleBefore.setUTCDate(staleBefore.getUTCDate()-settings.maxCountAgeDays);
  const [farms,ponds,farmers,feed,buyers,hatcheries,pendingBuyers,pendingHatcheries,deals]=await Promise.all([
    db.from('farms').select('*',{count:'exact',head:true}).is('archived_at',null),
    db.from('ponds').select('id,stocking_date').eq('status','ACTIVE'),
    db.from('profiles').select('*',{count:'exact',head:true}).eq('user_type','FARMER').eq('status','ACTIVE'),
    db.from('pond_feed_entries').select('quantity_kg').eq('feed_date',today),
    db.from('buyer_profiles').select('*',{count:'exact',head:true}).eq('verification_status','VERIFIED'),
    db.from('hatchery_profiles').select('*',{count:'exact',head:true}).eq('verification_status','VERIFIED'),
    db.from('buyer_profiles').select('*',{count:'exact',head:true}).eq('verification_status','PENDING'),
    db.from('hatchery_profiles').select('*',{count:'exact',head:true}).eq('verification_status','PENDING'),
    db.from('buyer_deals').select('*',{count:'exact',head:true}).in('status',['REQUESTED','CONFIRMED','HARVESTING','RECONCILIATION','DISPUTED']),
  ]);
  const failure=[farms,ponds,farmers,feed,buyers,hatcheries,pendingBuyers,pendingHatcheries,deals].find(result=>result.error)?.error;
  if(failure)throw failure;
  const activePonds=ponds.data??[];
  let staleCounts=0;
  if(activePonds.length){
    const {data:samples,error}=await db.from('count_samples').select('pond_id,sample_date').in('pond_id',activePonds.map(pond=>pond.id)).gte('sample_date',staleBefore.toISOString().slice(0,10));
    if(error)throw error;
    const fresh=new Set((samples??[]).map(sample=>sample.pond_id));
    staleCounts=activePonds.filter(pond=>{const doc=Math.floor((Date.now()-new Date(`${pond.stocking_date}T00:00:00Z`).getTime())/86400000)+1;return doc>=31&&!fresh.has(pond.id);}).length;
  }
  return {activeFarms:farms.count??0,activePonds:activePonds.length,farmers:farmers.count??0,feedTodayKg:(feed.data??[]).reduce((sum,row)=>sum+Number(row.quantity_kg),0),staleCounts,verifiedBuyers:buyers.count??0,verifiedHatcheries:hatcheries.count??0,pendingBuyers:pendingBuyers.count??0,pendingHatcheries:pendingHatcheries.count??0,activeDeals:deals.count??0};
}

export async function loadApplications():Promise<ApplicationCatalogRow[]>{
  if(!isSupabaseConfigured())return [];
  const db=await createSupabaseServerClient();
  const {data,error}=await db.from('application_catalog_items').select('id,name,default_unit,sort_order,active').eq('scope','PLATFORM').order('sort_order').order('name');
  if(error)throw error;
  return (data??[]).map(row=>({id:row.id,name:row.name,defaultUnit:text(row.default_unit),priority:row.sort_order,active:row.active}));
}

export async function loadAdminRows(key:RowKey):Promise<string[][]>{
  if(!isSupabaseConfigured()) return demoRows[key];
  const db=await createSupabaseServerClient();
  switch(key){
    case 'users': {
      const {data,error}=await db.from('profiles').select('id,full_name,user_type,status,created_at').order('created_at',{ascending:false}).limit(250);if(error)throw error;
      const ids=(data??[]).map(profile=>profile.id);if(!ids.length)return [];
      const [farms,buyers,hatcheries]=await Promise.all([db.from('farms').select('owner_user_id,location_text').in('owner_user_id',ids).is('archived_at',null),db.from('buyer_profiles').select('user_id,location').in('user_id',ids),db.from('hatchery_profiles').select('user_id,location').in('user_id',ids)]);
      const joinError=farms.error??buyers.error??hatcheries.error;if(joinError)throw joinError;
      const farmerLocations=new Map<string,string[]>();for(const farm of farms.data??[]){if(farm.location_text){const list=farmerLocations.get(farm.owner_user_id)??[];list.push(farm.location_text);farmerLocations.set(farm.owner_user_id,list);}}
      const buyerLocations=new Map((buyers.data??[]).map(row=>[row.user_id,row.location]));const hatcheryLocations=new Map((hatcheries.data??[]).map(row=>[row.user_id,row.location]));
      return (data??[]).map(profile=>{const location=profile.user_type==='FARMER'?farmerLocations.get(profile.id)?.join(' · '):profile.user_type==='BUYER'?buyerLocations.get(profile.id):profile.user_type==='HATCHERY'?hatcheryLocations.get(profile.id):null;return [profile.full_name,profile.user_type,profile.status,text(location),date(profile.created_at)];});
    }
    case 'farms': { const {data,error}=await db.from('farms').select('id,name,location_text,archived_at,owner_user_id').order('created_at',{ascending:false}).limit(250); if(error)throw error; return Promise.all((data??[]).map(async x=>{const [{data:owner},{count}]=await Promise.all([db.from('profiles').select('full_name').eq('id',x.owner_user_id).maybeSingle(),db.from('ponds').select('*',{count:'exact',head:true}).eq('farm_id',x.id)]);return [x.name,owner?.full_name??'—',`${count??0} ponds`,text(x.location_text),x.archived_at?'Archived':'Active'];})); }
    case 'buyers': { const {data,error}=await db.from('buyer_profiles').select('company_name,location,supports_vannamei,supports_tiger,rating,verification_status').order('company_name'); if(error)throw error; return (data??[]).map(x=>[x.company_name,text(x.location),[x.supports_vannamei?'Vannamei':'',x.supports_tiger?'Tiger':''].filter(Boolean).join(' · ')||'—',x.rating?`${x.rating} ★`:'—',x.verification_status]); }
    case 'hatcheries': { const {data,error}=await db.from('hatchery_profiles').select('id,company_name,location,rating,verification_status').eq('verification_status','VERIFIED').order('company_name'); if(error)throw error; return Promise.all((data??[]).map(async x=>{const {data:a}=await db.from('hatchery_species_availability').select('species,is_available').eq('hatchery_id',x.id);return [x.company_name,text(x.location),(a??[]).filter(y=>y.is_available).map(y=>y.species==='VANNAMEI'?'Vannamei':'Tiger').join(' · ')||'Unavailable',x.rating?`${x.rating} ★`:'—',x.verification_status];})); }
    case 'feedCatalog': { const {data,error}=await db.from('feed_products').select('brand,product_name,stage,species_scope,active').order('brand'); if(error)throw error; return (data??[]).map(x=>[x.brand,x.product_name,text(x.stage),x.species_scope??'Both',x.active?'Active':'Inactive']); }
    case 'feedPrices': { const {data,error}=await db.from('feed_prices').select('price_per_kg,effective_from,effective_to,feed_products(brand,product_name)').order('effective_from',{ascending:false}).limit(250); if(error)throw error; return (data??[]).map(x=>{const p=x.feed_products as unknown as {brand?:string;product_name?:string}|null;return [`${p?.brand??''} ${p?.product_name??''}`.trim()||'Feed product',`${money(x.price_per_kg)}/kg`,date(x.effective_from),date(x.effective_to),x.effective_to&&new Date(x.effective_to)<new Date()?'Expired':'Active'];}); }
    case 'applications': { const {data,error}=await db.from('application_catalog_items').select('name,default_unit,sort_order,scope,active').eq('scope','PLATFORM').order('sort_order'); if(error)throw error; return (data??[]).map(x=>[x.name,text(x.default_unit),String(x.sort_order),x.scope,x.active?'Active':'Inactive']); }
    case 'referencePrices': { const {data,error}=await db.from('reference_shrimp_prices').select('species,count_value,price_per_kg,price_date,market_location').order('price_date',{ascending:false}).limit(250); if(error)throw error; return (data??[]).map(x=>[x.species,String(x.count_value),`${money(x.price_per_kg)}/kg`,date(x.price_date),text(x.market_location)]); }
    case 'feedRules': { const {data,error}=await db.from('feed_rules').select('species,min_abw_g,max_abw_g,feed_percent,version,active').order('version',{ascending:false}).limit(250); if(error)throw error; return (data??[]).map(x=>[x.species,`${x.min_abw_g}–${x.max_abw_g} g`,`${x.feed_percent}%`,`v${x.version}`,x.active?'Active':'Inactive']); }
    case 'reviews': { const {data,error}=await db.from('reviews').select('subject_type,rating,dimensions,status,subject_id').order('created_at',{ascending:false}).limit(250); if(error)throw error; return (data??[]).map(x=>[String(x.subject_id).slice(0,8),x.subject_type,`${x.rating} ★`,Object.keys((x.dimensions??{}) as object).join(' · ')||'—',x.status]); }
    case 'deals': { const {data,error}=await db.from('buyer_deals').select('status,expected_count,indicative_price,ponds(name,farm_id),buyer_profiles(company_name)').order('created_at',{ascending:false}).limit(250); if(error)throw error; return (data??[]).map(x=>{const p=x.ponds as unknown as {name?:string;farm_id?:string}|null;const b=x.buyer_profiles as unknown as {company_name?:string}|null;return [p?.name??'Pond',p?.farm_id?String(p.farm_id).slice(0,8):'—',b?.company_name??'Buyer',`Count ${text(x.expected_count)} · ${money(x.indicative_price)}`,x.status];}); }
    case 'notifications': { const {data,error}=await db.from('notifications').select('type,title,body,read_at,user_id').order('created_at',{ascending:false}).limit(250); if(error)throw error; return (data??[]).map(x=>[x.type,String(x.user_id).slice(0,8),x.title,x.read_at?'Read':'Enabled',x.body.length>60?`${x.body.slice(0,57)}…`:x.body]); }
    case 'audit': { const {data,error}=await db.from('audit_logs').select('created_at,actor_user_id,action,entity_type,after_json').order('created_at',{ascending:false}).limit(250); if(error)throw error; return (data??[]).map(x=>[date(x.created_at),x.actor_user_id?String(x.actor_user_id).slice(0,8):'System',x.action,x.entity_type,JSON.stringify(x.after_json??{}).slice(0,80)]); }
  }
}
