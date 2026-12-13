import { redirect } from 'next/navigation';
import { createSupabaseServerClient, isSupabaseConfigured } from './supabase/server';

export type AdminContext={demo:boolean;name:string;email:string};
export async function requireAdmin(): Promise<AdminContext> {
  if(!isSupabaseConfigured()) {
    if(process.env.NODE_ENV==='production') throw new Error('Production Admin cannot start without Supabase configuration.');
    return {demo:true,name:'Platform Admin',email:'demo@aqualedger.local'};
  }
  const db=await createSupabaseServerClient();
  const {data:{user}}=await db.auth.getUser();
  if(!user) redirect('/login');
  const {data:profile}=await db.from('profiles').select('full_name,user_type,status').eq('id',user.id).single();
  if(profile?.user_type==='TECHNICIAN' && profile.status==='ACTIVE') redirect('/expert');
  if(!profile || profile.user_type!=='ADMIN' || profile.status!=='ACTIVE') redirect('/unauthorized');
  return {demo:false,name:profile.full_name,email:user.email??user.phone??'Admin'};
}

export async function requireExpert(): Promise<AdminContext & {role:'ADMIN'|'TECHNICIAN'}> {
  if (!isSupabaseConfigured()) {
    if(process.env.NODE_ENV==='production') throw new Error('Expert authentication is not configured.');
    return {demo:true,name:'Demo Technician',email:'demo@aqualedger.local',role:'TECHNICIAN'};
  }
  const db=await createSupabaseServerClient();
  const {data:{user}}=await db.auth.getUser();
  if(!user) redirect('/login');
  const {data:profile}=await db.from('profiles').select('full_name,user_type,status').eq('id',user.id).single();
  if(!profile || !['ADMIN','TECHNICIAN'].includes(profile.user_type) || profile.status!=='ACTIVE') redirect('/unauthorized');
  return {demo:false,name:profile.full_name,email:user.email??user.phone??'Expert',role:profile.user_type};
}
