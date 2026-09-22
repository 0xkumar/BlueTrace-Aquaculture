import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';
import { HarvestDeskClient, type DeskData } from './harvest-desk-client';

const columns='id,farm_name,pond_name,location,species,count_per_kg,estimated_biomass_kg,harvest_date,details,status,winning_price_per_kg,created_at,closed_at';
export async function HarvestDesk() {
  const admin=await requireAdmin();
  let data:DeskData={ponds:[],buyers:[],opportunities:[],invites:[],messages:[]};
  if(admin.demo) data={
    ponds:[{id:'demo-pond',name:'North pond',species:'VANNAMEI',farms:{name:'Demo Coastal Farm'}}],
    buyers:[{id:'demo-buyer-one',company_name:'Demo Coastal Seafood'},{id:'demo-buyer-two',company_name:'Demo Ocean Buyers'}],
    opportunities:[{id:'demo-offer',farm_name:'Demo Coastal Farm',pond_name:'North pond',location:'Andhra Pradesh',species:'VANNAMEI',count_per_kg:50,estimated_biomass_kg:2500,harvest_date:'2026-09-22',details:'Demo harvest. Morning collection; quote including transport and payment terms.',status:'OPEN',winning_price_per_kg:null}],
    invites:[{id:'demo-thread-one',opportunity_id:'demo-offer',buyer_id:'demo-buyer-one',outcome:'INVITED'},{id:'demo-thread-two',opportunity_id:'demo-offer',buyer_id:'demo-buyer-two',outcome:'INVITED'}],
    messages:[{id:'demo-message-one',invite_id:'demo-thread-one',sender_role:'BUYER',body:'We can collect in the morning. Spot payment, transport included.',price_per_kg:320,created_at:'2026-09-19T06:00:00Z'},{id:'demo-message-two',invite_id:'demo-thread-two',sender_role:'BUYER',body:'Our best price for this count. Payment on collection.',price_per_kg:310,created_at:'2026-09-19T06:05:00Z'}],
  };
  if(!admin.demo) {
    const db=await createSupabaseServerClient();
    const results=await Promise.all([
      db.from('ponds').select('id,name,species,farms(name)').eq('status','ACTIVE'),
      db.from('buyer_profiles').select('id,company_name').eq('verification_status','VERIFIED'),
      db.from('harvest_opportunities').select(columns).order('created_at',{ascending:false}),
      db.from('harvest_invites').select('id,opportunity_id,buyer_id,outcome'),
      db.from('harvest_messages').select('*').order('created_at'),
    ]);
    for(const result of results) if(result.error) throw result.error;
    data={ponds:results[0].data ?? [],buyers:results[1].data ?? [],opportunities:results[2].data ?? [],invites:results[3].data ?? [],messages:results[4].data ?? []} as unknown as DeskData;
  }
  return <HarvestDeskClient data={data} demo={admin.demo}/>;
}
