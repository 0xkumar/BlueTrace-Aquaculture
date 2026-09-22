'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { z } from 'zod';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';

const num=(name:string,min=0)=>z.coerce.number({message:`${name} must be a number`}).min(min);

export type FormState={error?:string};

export async function createMasterRecord(section:string,_prev:FormState,formData:FormData):Promise<FormState>{
  await requireAdmin();
  const db=await createSupabaseServerClient();
  const {data:{user}}=await db.auth.getUser();
  if(!user)return {error:'Your admin session expired.'};
  try{
    if(section==='feed-catalog'){
      const v=z.object({brand:z.string().trim().min(1),product_name:z.string().trim().min(1),stage:z.string().trim().optional(),species_scope:z.enum(['','VANNAMEI','TIGER'])}).parse(Object.fromEntries(formData));
      const {error}=await db.from('feed_products').insert({brand:v.brand,product_name:v.product_name,stage:v.stage||null,species_scope:v.species_scope||null,active:true}); if(error)throw error;
    }else if(section==='feed-prices'){
      const v=z.object({feed_product_id:z.string().uuid(),price_per_kg:num('Price',0),effective_from:z.string().min(1)}).parse(Object.fromEntries(formData));
      const {error}=await db.from('feed_prices').insert({...v,created_by_admin:user.id}); if(error)throw error;
    }else if(section==='applications'){
      const v=z.object({name:z.string().trim().min(1),default_unit:z.string().trim().min(1),sort_order:z.coerce.number().int().min(0)}).parse(Object.fromEntries(formData));
      const {error}=await db.from('application_catalog_items').insert({scope:'PLATFORM',name:v.name,normalized_name:v.name.toLocaleLowerCase(),default_unit:v.default_unit,sort_order:v.sort_order,active:true,created_by:user.id}); if(error)throw error;
    }else if(section==='reference-prices'){
      const v=z.object({species:z.enum(['VANNAMEI','TIGER']),count_value:num('Count',0.01),price_per_kg:num('Price',0),price_date:z.string().min(1),market_location:z.string().trim().optional()}).parse(Object.fromEntries(formData));
      const {error}=await db.from('reference_shrimp_prices').insert({...v,market_location:v.market_location||null,created_by:user.id}); if(error)throw error;
    }else if(section==='feed-rules'){
      const raw=Object.fromEntries(formData);
      if(raw.domain_approved!=='yes')return {error:'Feed rules cannot be published until the domain owner explicitly approves the biological rule.'};
      const v=z.object({species:z.enum(['VANNAMEI','TIGER']),min_abw_g:num('Minimum ABW',0.001),max_abw_g:num('Maximum ABW',0.001),feed_percent:num('Feed percent',0.001),version:z.coerce.number().int().positive(),effective_from:z.string().min(1)}).parse(raw);
      if(v.max_abw_g<v.min_abw_g)return {error:'Maximum ABW must be greater than or equal to minimum ABW.'};
      const {error}=await db.from('feed_rules').insert({...v,active:true,created_by:user.id}); if(error)throw error;
    }else return {error:'This module does not support creation from this form.'};
  }catch(error){return {error:error instanceof Error?error.message:'The record could not be saved.'};}
  revalidatePath(`/${section}`);
  redirect(`/${section}`);
}
