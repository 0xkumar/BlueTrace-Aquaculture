import { requireAdmin } from './auth';
import { createSupabaseServerClient } from './supabase/server';
import { type MarketPriceRow } from './reference-price-input';

export async function loadReferencePrices() {
  const admin = await requireAdmin();
  const rows: MarketPriceRow[] = [];
  if (admin.demo) {
    for (const [index, count] of [30, 40, 50, 60, 70, 80].entries()) {
      rows.push({ id: `c9100000-0000-4000-8000-${String(index + 1).padStart(12, '0')}`, species: 'VANNAMEI', market: 'India', count_value: count, price_per_kg: [430, 370, 320, 285, 260, 235][index] });
      rows.push({ id: `c9200000-0000-4000-8000-${String(index + 1).padStart(12, '0')}`, species: 'TIGER', market: 'India', count_value: count, price_per_kg: [660, 560, 480, 415, 370, 325][index] });
    }
    return { rows, markets: ['India'], demo: true };
  }
  const db = await createSupabaseServerClient();
  for (let offset = 0; ; offset += 500) {
    const { data, error } = await db.from('current_reference_shrimp_prices')
      .select('id,species,count_value,price_per_kg,market_location')
      .order('id').range(offset, offset + 499);
    if (error) throw new Error('Could not load shrimp prices. Refresh the page and try again.');
    for (const row of data ?? []) {
      rows.push({ id: row.id, species: row.species, market: row.market_location ?? '', count_value: Number(row.count_value), price_per_kg: Number(row.price_per_kg) });
    }
    if (!data || data.length < 500) break;
  }
  // Empty publications remain selectable so an admin can republish a cleared market.
  const markets = new Set<string>();
  for (let offset = 0; ; offset += 500) {
    const { data, error } = await db.from('current_reference_price_lists')
      .select('market_key').eq('species', 'VANNAMEI')
      .order('market_key').range(offset, offset + 499);
    if (error) throw new Error('Could not load shrimp price markets. Refresh the page and try again.');
    for (const row of data ?? []) markets.add(row.market_key);
    if (!data || data.length < 500) break;
  }
  return { rows, markets: [...markets], demo: false };
}
