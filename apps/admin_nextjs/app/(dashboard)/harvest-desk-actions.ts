'use server';

import { revalidatePath } from 'next/cache';
import { z } from 'zod';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';

export type HarvestActionState = {error?:string; message?:string};
export async function harvestDeskAction(_state:HarvestActionState, form:FormData):Promise<HarvestActionState> {
  const admin = await requireAdmin();
  if(admin.demo) return {error:'Demo only. Connect Supabase to send invitations, messages or confirmations.'};
  const db = await createSupabaseServerClient();
  const action = form.get('action');
  let result;
  if(action==='publish') {
    const parsed=z.object({pond:z.string().uuid(),count:z.coerce.number().positive().max(1000),biomass:z.coerce.number().positive().max(100000000),date:z.string().regex(/^\d{4}-\d{2}-\d{2}$/),details:z.string().trim().max(2000),buyers:z.array(z.string().uuid()).min(1)}).safeParse({...Object.fromEntries(form),buyers:form.getAll('buyers')});
    if(!parsed.success) return {error:'Choose a pond, count, estimated biomass, date and at least one approved buyer.'};
    const p=parsed.data;
    result=await db.rpc('publish_harvest_opportunity',{p_pond_id:p.pond,p_count:p.count,p_biomass:p.biomass,p_date:p.date,p_details:p.details,p_buyers:p.buyers});
  } else if(action==='message') {
    const parsed=z.object({invite:z.string().uuid(),body:z.string().trim().min(1).max(2000)}).safeParse(Object.fromEntries(form));
    if(!parsed.success) return {error:'Enter a message of 1–2,000 characters.'};
    result=await db.rpc('send_harvest_message',{p_invite_id:parsed.data.invite,p_body:parsed.data.body,p_price:null});
  } else if(action==='confirm'||action==='cancel') {
    const id=z.string().uuid().safeParse(form.get('id'));
    if(!id.success || form.get('acknowledge')!=='yes') return {error:'Review and confirm this action first.'};
    result=action==='confirm'?await db.rpc('confirm_harvest_offer',{p_message_id:id.data}):await db.rpc('cancel_harvest_opportunity',{p_id:id.data});
  } else return {error:'Unknown action.'};
  if(result.error) return {error:result.error.message};
  revalidatePath('/harvest-desk');
  return {message:action==='publish'?'Harvest sent privately to selected buyers.':action==='confirm'?'Offer confirmed. All invited buyers can see the final price; only you can see the winner’s identity.':action==='cancel'?'Offer cancelled.':'Message sent privately.'};
}
