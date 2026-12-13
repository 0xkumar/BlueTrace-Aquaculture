'use server';
import { revalidatePath } from 'next/cache';
import { requireAdmin } from '@/lib/auth';
import { createSupabaseServerClient } from '@/lib/supabase/server';
import { priceBatchSchema, priceValidationMessage, type PriceSaveResult } from '@/lib/reference-price-input';

export async function saveReferencePrices(payload: unknown): Promise<PriceSaveResult> {
  const admin = await requireAdmin();
  const parsed = priceBatchSchema.safeParse(payload);
  if (!parsed.success) return { error: priceValidationMessage(parsed.error) };
  if (admin.demo) return { error: 'This is a design demo. Prices can only be saved in the connected Admin Console.' };
  const input = parsed.data;
  try {
    const db = await createSupabaseServerClient();
    const { data, error } = await db.rpc('save_current_reference_price_batch', {
      p_species: input.species, p_market: input.market || null,
      p_expected: input.expected, p_rows: input.rows,
    });
    if (error) {
      if (error.code === '40001') return { error: 'This list changed while you were editing. Reload the latest prices before saving again.' };
      if (error.code === 'PGRST202') return { error: 'The current prices database update has not been installed yet. Run the supplied persistent prices SQL update, then try again.' };
      if (error.code === '42501') return { error: 'Your account no longer has permission to edit prices.' };
      return { error: 'Prices could not be saved. Your changes are still here; check the list and try again.' };
    }
    if (!Array.isArray(data)) return { error: 'Could not confirm the saved prices. Reload the price list before retrying.' };
    revalidatePath('/reference-prices');
    return { rows: data, message: 'All price changes saved.' };
  } catch {
    return { error: 'Could not confirm the save. Your changes are still here; reload the latest prices before retrying.' };
  }
}
