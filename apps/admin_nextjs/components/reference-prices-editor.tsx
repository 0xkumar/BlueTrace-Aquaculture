'use client';

import { useEffect, useRef, useState, useTransition } from 'react';
import { saveReferencePrices } from '@/app/(dashboard)/reference-prices/actions';
import { priceBatchSchema, priceValidationMessage, type MarketPriceRow, type PriceRow, type PriceSpecies } from '@/lib/reference-price-input';

type DraftRow = { key: string; id: string | null; count: string; price: string; removed: boolean };
type Draft = { expected: PriceRow[]; rows: DraftRow[] };
const draftRows = (rows: PriceRow[]): DraftRow[] => rows.map(row => ({
  key: row.id, id: row.id, count: String(row.count_value), price: String(row.price_per_kg), removed: false,
}));
function changes(draft: Draft) {
  const original = new Map(draft.expected.map(row => [row.id, row]));
  const counts = { added: 0, edited: 0, removed: 0 };
  for (const row of draft.rows) {
    const previous = row.id ? original.get(row.id) : undefined;
    if (row.removed) { if (previous) counts.removed++; }
    else if (!previous) counts.added++;
    else if (row.count.trim() === '' || row.price.trim() === '' || Number(row.count) !== previous.count_value || Number(row.price) !== previous.price_per_kg) counts.edited++;
  }
  return counts;
}
const totalChanges = (draft: Draft) => Object.values(changes(draft)).reduce((total, value) => total + value, 0);
const listKey = (species: PriceSpecies, market: string) => JSON.stringify([species, market]);

export function ReferencePricesEditor({ rows, markets: savedMarkets, demo }: { rows: MarketPriceRow[]; markets: string[]; demo: boolean }) {
  const species = 'VANNAMEI' as const;
  const [market, setMarket] = useState('India');
  const markets = [...new Set(['India', market, ...savedMarkets, ...rows.filter(row => row.species === species).map(row => row.market)])];
  const [drafts, setDrafts] = useState<Record<string, Draft>>({});
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');
  const [saving, startSaving] = useTransition();
  const pending = saving;
  const nextKey = useRef(0);
  const key = listKey(species, market);
  const expected = rows.filter(row => row.species === species && row.market === market)
    .map(({ id, count_value, price_per_kg }) => ({ id, count_value, price_per_kg }))
    .sort((a, b) => a.count_value - b.count_value);
  const draft = drafts[key] ?? { expected, rows: draftRows(expected) };
  const counts = changes(draft);
  const dirty = totalChanges(draft) > 0;
  const otherChanges = Object.entries(drafts).filter(([id]) => id !== key).reduce((total, [, value]) => total + totalChanges(value), 0);
  const hasUnsaved = dirty || otherChanges > 0;
  const speciesName = 'Vannamei';

  useEffect(() => {
    if (!hasUnsaved) return;
    const warn = (event: BeforeUnloadEvent) => { event.preventDefault(); event.returnValue = ''; };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [hasUnsaved]);

  function update(next: DraftRow[]) {
    setDrafts(previous => ({ ...previous, [key]: { ...draft, rows: next } }));
    setError(''); setMessage('');
  }
  function edit(rowKey: string, field: 'count' | 'price', value: string) {
    update(draft.rows.map(row => row.key === rowKey ? { ...row, [field]: value } : row));
  }
  function remove(row: DraftRow) {
    update(row.id ? draft.rows.map(value => value.key === row.key ? { ...value, removed: true } : value) : draft.rows.filter(value => value.key !== row.key));
  }
  function save() {
    setError(''); setMessage('');
    const parsed = priceBatchSchema.safeParse({
      species, market, expected: draft.expected,
      rows: draft.rows.filter(row => !row.removed).map(row => ({
        id: row.id, count_value: row.count.trim() === '' ? NaN : Number(row.count),
        price_per_kg: row.price.trim() === '' ? NaN : Number(row.price),
      })),
    });
    if (!parsed.success) { setError(priceValidationMessage(parsed.error)); return; }
    startSaving(async () => {
      try {
        const result = await saveReferencePrices(parsed.data);
        if ('error' in result) { setError(result.error); return; }
        setDrafts(previous => ({ ...previous, [key]: { expected: result.rows, rows: draftRows(result.rows) } }));
        setMessage(`${speciesName}: ${result.message}`);
      } catch {
        setError('Could not confirm the save. Your edits are still here. Reload the latest prices before retrying.');
      }
    });
  }

  return <div className="price-editor">
    <div className="price-editor-head">
      <div><h1>Shrimp market prices</h1><p>Saved prices stay in Today Prices until you update them.</p></div>
    </div>
    {demo && <div className="price-demo" role="note">Demo prices for preview. Connect Supabase to publish prices to the app.</div>}
    <div className="price-filters">
      <div className="price-species"><strong>Vannamei</strong></div>
      <label className="price-market">Market<select aria-label="Market" value={market} disabled={pending} onChange={event => { setMarket(event.target.value); setError(''); setMessage(''); }}>{markets.map(value => <option key={value} value={value}>{value || 'Reference market'}</option>)}</select></label>
    </div>
    {error && <div className="price-feedback price-error" role="alert">{error}</div>}
    {message && <div className="price-feedback price-success" role="status">{message}</div>}
    <div className="price-card">
      <div className="price-toolbar"><div><h2>{speciesName} prices</h2><p>Count per kg · Price in ₹ per kg</p></div>
        <button type="button" className="button button-secondary" disabled={pending || draft.rows.filter(row => !row.removed).length >= 500} onClick={() => update([...draft.rows, { key: `new-${nextKey.current++}`, id: null, count: '', price: '', removed: false }])}>＋ Add count</button>
      </div>
      <div className="price-table-scroll"><table className="price-edit-table" aria-label={`${speciesName} editable prices`}>
        <thead><tr><th scope="col">Count</th><th scope="col">Price</th><th scope="col">Remove</th></tr></thead>
        <tbody>{draft.rows.map(row => {
          const old = draft.expected.find(value => value.id === row.id);
          const edited = !old || Number(row.count) !== old.count_value || Number(row.price) !== old.price_per_kg || row.count === '' || row.price === '';
          return <tr key={row.key} className={row.removed ? 'price-removed' : edited ? 'price-changed' : ''}>
            <td>{row.removed ? <s>{row.count}</s> : <input autoFocus={!row.id} aria-label={`Count ${row.count || 'new row'}`} type="number" inputMode="decimal" min="0.01" max="99999999.99" step="0.01" value={row.count} disabled={pending} onChange={event => edit(row.key, 'count', event.target.value)}/>}</td>
            <td>{row.removed ? <s>₹{row.price}</s> : <label className="price-amount"><span aria-hidden="true">₹</span><input aria-label={`Price for count ${row.count || 'new row'}`} type="number" inputMode="decimal" min="0" max="9999999999.99" step="0.01" value={row.price} disabled={pending} onChange={event => edit(row.key, 'price', event.target.value)}/></label>}</td>
            <td>{row.removed ? <button type="button" className="price-undo" disabled={pending} onClick={() => update(draft.rows.map(value => value.key === row.key ? { ...value, removed: false } : value))}>Undo</button> : <button type="button" className="price-delete" disabled={pending} aria-label={`Remove count ${row.count || 'new row'}`} title="Remove count" onClick={() => remove(row)}><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7M14 10v7"/></svg></button>}</td>
          </tr>;
        })}</tbody>
      </table></div>
      {draft.rows.length === 0 && <div className="price-empty"><strong>No prices published</strong><p>Add counts and prices, then save the list.</p></div>}
      <div className="price-savebar"><div><strong>{dirty ? Object.entries(counts).filter(([, count]) => count > 0).map(([label, count]) => `${count} ${label}`).join(' · ') : 'No unsaved changes'}</strong><p>Changes appear in the app after saving.</p></div><div className="price-save-actions">
        <button type="button" className="price-discard" disabled={pending || !dirty} onClick={() => update(draftRows(draft.expected))}>Discard</button>
        <button type="button" className="button button-primary" disabled={pending || !dirty || demo} onClick={save}>{saving ? 'Saving…' : 'Save all changes'}</button>
      </div></div>
    </div>
    <p className="price-help"><b>One save for the whole list.</b> Add counts, edit prices directly, or remove a row.<br/>You can undo a removal before saving. Edits stay here when you switch markets.</p>
    {otherChanges > 0 && <p className="price-other-drafts" role="status">{otherChanges} unsaved {otherChanges === 1 ? 'change' : 'changes'} in another market. Open that list to save them.</p>}
  </div>;
}
