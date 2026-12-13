import { notFound, redirect } from 'next/navigation';
import { PageHeader } from '@/components/ui';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient, isSupabaseConfigured } from '@/lib/supabase/server';
import { MasterForm } from './master-form';

const allowed=new Set(['feed-catalog','feed-prices','applications','reference-prices','feed-rules']);
const titles:Record<string,string>={'feed-catalog':'Add feed product','feed-prices':'Add feed price','applications':'Add default application','reference-prices':'Add shrimp reference price','feed-rules':'Add feed rule'};
export default async function NewMasterPage({params}:{params:Promise<{section:string}>}){
 const {section}=await params; if(!allowed.has(section))notFound(); await requireAdmin();
 if(section==='reference-prices')redirect('/reference-prices');
 let products:{id:string;label:string}[]=[];
 if(section==='feed-prices'&&isSupabaseConfigured()){const db=await createSupabaseServerClient();const {data}=await db.from('feed_products').select('id,brand,product_name').eq('active',true).order('brand');products=(data??[]).map(p=>({id:p.id,label:`${p.brand} · ${p.product_name}`}));}
 return <div className="page narrow-page"><PageHeader title={titles[section]} description="Changes are validated server-side and protected by Admin-only row-level security."/><MasterForm section={section} products={products}/></div>;
}
