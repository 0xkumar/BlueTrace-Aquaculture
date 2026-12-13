'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { z } from 'zod';
import { requireAdmin, requireExpert } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';

export type SupportState={error?:string;success?:string;savedId?:string};
const demoError={error:'This is a demo preview. Connect Supabase to save changes.'};

export async function saveSafetyEvent(_previous:SupportState,form:FormData):Promise<SupportState> {
  const admin=await requireAdmin();
  if(admin.demo) return demoError;
  const points=(key:string)=>String(form.get(key)??'').split(/\r?\n/).map(s=>s.trim()).filter(Boolean);
  const schema=z.object({id:z.union([z.uuid(),z.literal('')]),title:z.string().trim().min(3).max(120),summary:z.string().trim().max(1000),dos:z.array(z.string().min(3).max(1500)).max(40),donts:z.array(z.string().min(3).max(1500)).max(40),published:z.boolean(),sort_order:z.coerce.number().int().min(0).max(10000)});
  const parsed=schema.safeParse({id:form.get('id')??'',title:form.get('title'),summary:form.get('summary'),dos:points('dos'),donts:points('donts'),published:form.get('published')==='on',sort_order:form.get('sort_order')});
  if(!parsed.success) return {error:'Check the title, display order and checklist points (3–1500 characters each; up to 40 per list).'};
  const value=parsed.data;
  if(value.published && (!value.dos.length || !value.donts.length)) return {error:'Add at least one Do and one Don’t before publishing.'};
  const db=await createSupabaseServerClient();
  const {data,error}=await db.rpc('save_safety_event',{p_id:value.id||null,p_title:value.title,p_summary:value.summary,p_dos:value.dos,p_donts:value.donts,p_published:value.published,p_sort_order:value.sort_order});
  if(error) return {error:'Could not save the event. Check your connection and try again.'};
  revalidatePath('/events-safety');
  return {savedId:String(data),success:value.published?'Event published. Users can now read it.':'Draft saved. It is hidden from users.'};
}

export async function setTechnicianAccess(_previous:SupportState,form:FormData):Promise<SupportState> {
  const admin=await requireAdmin();
  if(admin.demo) return demoError;
  const id=z.uuid().safeParse(form.get('user_id'));
  const enabled=form.get('enabled');
  if(!id.success || !['true','false'].includes(String(enabled))) return {error:'Choose an account and access level.'};
  const db=await createSupabaseServerClient();
  const {error}=await db.rpc('set_technician_access',{p_user_id:id.data,p_enabled:enabled==='true'});
  if(error) return {error:'Use an active, dedicated account with no farm, team membership or business registration.'};
  revalidatePath('/technicians');
  return {success:enabled==='true'?'Technician access granted. The account can open its expert inbox.':'Technician access removed.'};
}

export async function signOutExpert():Promise<void> {
  const staff=await requireExpert();
  if(!staff.demo) await (await createSupabaseServerClient()).auth.signOut();
  redirect('/login');
}
