'use server';

import { revalidatePath } from 'next/cache';
import { z } from 'zod';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';

const inputSchema = z.object({itemId:z.string().uuid(),active:z.boolean()});

export async function setApplicationActive(itemId:string,active:boolean) {
  await requireAdmin();
  const input=inputSchema.parse({itemId,active});
  const db=await createSupabaseServerClient();
  const {error}=await db.rpc('set_platform_application_active',{p_item_id:input.itemId,p_active:input.active});
  if(error)throw new Error(error.message);
  revalidatePath('/applications');
}
