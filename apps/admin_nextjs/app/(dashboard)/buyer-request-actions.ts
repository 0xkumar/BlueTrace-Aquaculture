'use server';

import { revalidatePath } from 'next/cache';
import { z } from 'zod';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient, isSupabaseConfigured } from '@/lib/supabase/server';

export type BuyerReviewState = {message?: string; error?: string};

export async function reviewBuyerRequest(
  _previous: BuyerReviewState,
  formData: FormData,
): Promise<BuyerReviewState> {
  const admin = await requireAdmin();
  const parsed = z.object({
    requestId: z.string().uuid(),
    decision: z.enum(['approve', 'reject']),
    reason: z.string().trim().max(1000).optional(),
  }).safeParse(Object.fromEntries(formData));
  if (!parsed.success) return {error: 'The review request is invalid.'};
  if (parsed.data.decision === 'reject' && !parsed.data.reason) {
    return {error: 'Enter a reason so the buyer knows what to correct.'};
  }
  if (!isSupabaseConfigured() || admin.demo) {
    return {message: 'Demo review validated. Connect Supabase to persist it.'};
  }
  const db = await createSupabaseServerClient();
  const {error} = await db.rpc('review_buyer_join_request', {
    p_request_id: parsed.data.requestId,
    p_approve: parsed.data.decision === 'approve',
    p_review_note: parsed.data.reason || null,
  });
  if (error) return {error: error.message};
  revalidatePath('/buyer-requests');
  revalidatePath('/buyers');
  revalidatePath('/', 'layout');
  return {
    message: parsed.data.decision === 'approve'
      ? 'Buyer approved. Private harvest invitations are now enabled.'
      : 'Application rejected and the buyer was notified.',
  };
}

