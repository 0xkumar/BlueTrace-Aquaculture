import { requireAdmin } from './auth';
import { createSupabaseServerClient } from './supabase/server';

export type SafetyEvent = {id:string;title:string;summary:string;dos:string[];donts:string[];published:boolean;sort_order:number};
export type TechnicianAccount = {id:string;full_name:string;mobile:string|null;user_type:string;status:string};

export async function loadSafetyEvents(): Promise<SafetyEvent[]> {
  const admin=await requireAdmin();
  if(admin.demo) return [{id:'demo-event',title:'Pond Preparation',summary:'Add your approved pond preparation guidance.',dos:[],donts:[],published:false,sort_order:10}];
  const db=await createSupabaseServerClient();
  const {data,error}=await db.from('safety_events').select('id,title,summary,dos,donts,published,sort_order').order('sort_order').order('title');
  if(error) throw new Error('Events could not be loaded. Check the database migration and connection.');
  return data;
}

export async function loadTechnicianAccounts(): Promise<TechnicianAccount[]> {
  const admin=await requireAdmin();
  if(admin.demo) return [];
  const db=await createSupabaseServerClient();
  const {data,error}=await db.from('profiles').select('id,full_name,mobile,user_type,status').in('user_type',['FARMER','TECHNICIAN']).order('full_name');
  if(error) throw new Error('Accounts could not be loaded.');
  return data;
}
