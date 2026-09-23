'use server';

import { revalidatePath } from 'next/cache';
import { z } from 'zod';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient, isSupabaseConfigured } from '@/lib/supabase/server';

export type HatcheryReviewState = {message?: string; error?: string};

export async function reviewHatcheryRequest(
  _previous: HatcheryReviewState,
  formData: FormData,
): Promise<HatcheryReviewState> {
  const admin = await requireAdmin();
  const parsed = z.object({
    requestId: z.string().uuid(),
    decision: z.enum(['approve', 'reject']),
    reason: z.string().trim().max(1000).optional(),
  }).safeParse(Object.fromEntries(formData));
  if (!parsed.success) return {error: 'The review request is invalid.'};
  if (parsed.data.decision === 'reject' && !parsed.data.reason) {
    return {error: 'Enter a reason so the hatchery knows what to correct.'};
  }
  if (!isSupabaseConfigured() || admin.demo) {
    return {message: 'Demo review validated. Connect Supabase to persist it.'};
  }
  const db = await createSupabaseServerClient();
  const {error} = await db.rpc('review_hatchery_join_request', {
    p_request_id: parsed.data.requestId,
    p_approve: parsed.data.decision === 'approve',
    p_review_note: parsed.data.reason || null,
  });
  if (error) return {error: error.message};
  revalidatePath('/hatchery-requests');
  revalidatePath('/hatcheries');
  revalidatePath('/', 'layout');
  return {
    message: parsed.data.decision === 'approve'
      ? 'Hatchery approved and published to farmers.'
      : 'Application rejected and the hatchery was notified.',
  };
}
