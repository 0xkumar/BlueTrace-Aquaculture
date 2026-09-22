'use server';

import { revalidatePath } from 'next/cache';
import { z } from 'zod';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient, isSupabaseConfigured } from '@/lib/supabase/server';

export type SettingsState = {message?: string; error?: string};

export async function savePlatformSettings(_previous: SettingsState, formData: FormData): Promise<SettingsState> {
  const admin = await requireAdmin();
  const parsed = z.object({
    maxCountAgeDays: z.coerce.number().int().min(1).max(30),
    feedAverageDays: z.coerce.number().int().min(1).max(14),
  }).safeParse(Object.fromEntries(formData));
  if (!parsed.success) return {error:'Count age must be 1–30 days and feed averaging must be 1–14 days.'};
  if (!isSupabaseConfigured() || admin.demo) return {message:'Demo settings validated. Connect Supabase to persist them.'};
  const db = await createSupabaseServerClient();
  const {data:{user}} = await db.auth.getUser();
  if (!user) return {error:'Your admin session expired.'};
  const featureFlags = {
    buyerMarketplace: formData.get('buyerMarketplace') === 'on',
    hatcheries: formData.get('hatcheries') === 'on',
    workerAccounts: formData.get('workerAccounts') === 'on',
    advancedPnl: formData.get('advancedPnl') === 'on',
  };
  const {error} = await db.rpc('update_platform_settings', {
    p_max_count_age_days:parsed.data.maxCountAgeDays,
    p_feed_average_days:parsed.data.feedAverageDays,
    p_feature_flags:featureFlags,
  });
  if (error) return {error:error.message};
  revalidatePath('/settings');
  return {message:'Platform settings saved.'};
}
