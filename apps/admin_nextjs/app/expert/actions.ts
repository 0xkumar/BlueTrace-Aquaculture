'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { z } from 'zod';
import { requireAdmin, requireExpert } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';

export type SupportState={error?:string;success?:string;savedId?:string};
const demoError={error:'This is a demo preview. Connect Supabase to save changes.'};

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
