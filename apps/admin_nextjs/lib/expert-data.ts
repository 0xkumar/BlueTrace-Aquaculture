import { requireAdmin } from './auth';
import { createSupabaseServerClient } from './supabase/server';

export type TechnicianAccount = {id:string;full_name:string;mobile:string|null;user_type:string;status:string};

export async function loadTechnicianAccounts(): Promise<TechnicianAccount[]> {
  const admin=await requireAdmin();
  if(admin.demo) return [];
  const db=await createSupabaseServerClient();
  const {data,error}=await db.from('profiles').select('id,full_name,mobile,user_type,status').in('user_type',['FARMER','TECHNICIAN']).order('full_name');
  if(error) throw new Error('Accounts could not be loaded.');
  return data;
}
