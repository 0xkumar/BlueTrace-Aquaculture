import { z } from 'zod';

const decimal = (max: number, minimum: number) => z.number().finite().min(minimum).max(max)
  .refine(value => Number(value.toFixed(2)) === value, 'Use at most two decimal places.');
const values = { count_value: decimal(99999999.99, 0.01), price_per_kg: decimal(9999999999.99, 0) };
export const priceRowSchema = z.object({ id: z.string().uuid(), ...values });
export const priceBatchSchema = z.object({
  species: z.literal('VANNAMEI'),
  market: z.string().max(120),
  expected: z.array(priceRowSchema).max(500),
  rows: z.array(z.object({ id: z.string().uuid().nullable(), ...values })).max(500),
}).superRefine((input, context) => {
  const counts = new Set<number>(); const ids = new Set<string>();
  const expectedIds = new Set(input.expected.map(row => row.id));
  if (expectedIds.size !== input.expected.length) context.addIssue({ code: 'custom', message: 'Reload the price list and try again.', path: ['expected'] });
  input.rows.forEach((row, index) => {
    if (counts.has(row.count_value)) context.addIssue({ code: 'custom', message: `Count ${row.count_value} appears twice.`, path: ['rows', index, 'count_value'] });
    counts.add(row.count_value);
    if (row.id && (ids.has(row.id) || !expectedIds.has(row.id))) context.addIssue({ code: 'custom', message: 'Reload the price list and try again.', path: ['rows', index, 'id'] });
    if (row.id) ids.add(row.id);
  });
});
export type PriceSpecies = 'VANNAMEI' | 'TIGER';
export type PriceRow = z.infer<typeof priceRowSchema>;
export type PriceBatch = z.infer<typeof priceBatchSchema>;
export type MarketPriceRow = PriceRow & { species: PriceSpecies; market: string };
export type PriceSaveResult = { error: string } | { rows: PriceRow[]; message: string };
export function priceValidationMessage(error: z.ZodError) {
  const issue = error.issues[0];
  if (issue.path[0] === 'rows' && typeof issue.path[1] === 'number') {
    const field = issue.path[2] === 'count_value' ? 'Count' : 'Price';
    return `Row ${issue.path[1] + 1}: ${field} — ${issue.message}`;
  }
  return issue.message;
}
