import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import ts from 'typescript';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
function compile(path, mocks = {}) {
  const source = fs.readFileSync(new URL(path, import.meta.url), 'utf8');
  const code = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, jsx: ts.JsxEmit.ReactJSX } }).outputText;
  const exports = {};
  new Function('require', 'exports', code)(name => mocks[name] ?? require(name), exports);
  return exports;
}
const inputs = compile('../lib/reference-price-input.ts');
const ids = ['c9100000-0000-4000-8000-000000000001', 'c9100000-0000-4000-8000-000000000002'];
const before = [{ id: ids[0], count_value: 30, price_per_kg: 430 }, { id: ids[1], count_value: 40, price_per_kg: 370 }];
function payload(overrides = {}) { return { species: 'VANNAMEI', market: 'India', expected: before, rows: [{ ...before[0], price_per_kg: 450 }, { id: null, count_value: 50, price_per_kg: 320 }], ...overrides }; }
function setup({ role = 'ADMIN', demo = false, error = null, throws = false } = {}) {
  const calls = [];
  const mocks = {
    '@/lib/reference-price-input': inputs,
    '@/lib/auth': { requireAdmin: async () => { calls.push('auth'); if (role !== 'ADMIN') throw Error('Admin required'); return { demo }; } },
    'next/cache': { revalidatePath: path => calls.push(path) },
    '@/lib/supabase/server': { createSupabaseServerClient: async () => ({ rpc: async (name, params) => {
      calls.push({ name, params }); if (throws) throw Error('Disconnected');
      return { error, data: [{ ...before[0], price_per_kg: 450 }] };
    } }) },
  };
  return { run: compile('../app/(dashboard)/reference-prices/actions.ts', mocks).saveReferencePrices, calls };
}
test('admin sends additions, edits and removal together in one RPC', async () => {
  const { run, calls } = setup(); const result = await run(payload());
  assert.equal(result.message, 'All price changes saved.');
  const rpc = calls.filter(call => call.name); assert.equal(rpc.length, 1);
  assert.deepEqual(rpc[0], { name: 'save_current_reference_price_batch', params: { p_species: 'VANNAMEI', p_market: 'India', p_expected: before, p_rows: payload().rows } });
  assert.ok(calls.includes('/reference-prices'));
});
test('Tiger prices are unavailable and never reach persistence', async () => {
  const { run, calls } = setup();
  assert.ok((await run(payload({ species: 'TIGER' }))).error);
  assert.equal(calls.filter(call => call.name).length, 0);
});
test('removing every count submits a deliberate empty list with its original snapshot', async () => {
  const { run, calls } = setup(); assert.ok((await run(payload({ rows: [] }))).message);
  assert.deepEqual(calls.find(call => call.name).params.p_rows, []);
  assert.deepEqual(calls.find(call => call.name).params.p_expected, before);
});
test('duplicate counts, blanks, negatives and excess precision never write', async () => {
  for (const value of [
    payload({ rows: [{ id: null, count_value: 30, price_per_kg: 100 }, { id: null, count_value: 30, price_per_kg: 200 }] }),
    payload({ rows: [{ id: null, count_value: NaN, price_per_kg: 1 }] }),
    payload({ rows: [{ id: null, count_value: 0, price_per_kg: 1 }] }),
    payload({ rows: [{ id: null, count_value: 30, price_per_kg: -1 }] }),
    payload({ rows: [{ id: null, count_value: 30, price_per_kg: 100.001 }] }),
    payload({ rows: [{ id: 'c9100000-0000-4000-8000-000000000099', count_value: 30, price_per_kg: 1 }] }),
  ]) {
    const { run, calls } = setup(); assert.ok((await run(value)).error); assert.equal(calls.some(call => call.name), false);
  }
});
test('farmer and technician cannot invoke the action directly', async () => {
  for (const role of ['FARMER', 'TECHNICIAN']) { const { run, calls } = setup({ role }); await assert.rejects(run(payload()), /Admin required/); assert.equal(calls.some(call => call.name), false); }
});
test('demo mode cannot publish illustrative prices', async () => {
  const { run, calls } = setup({ demo: true }); assert.ok((await run(payload())).error); assert.equal(calls.some(call => call.name), false);
});
test('stale, unauthorized, missing-migration and network failures never report success', async () => {
  for (const code of ['40001', '42501', 'PGRST202', '23505']) {
    const { run, calls } = setup({ error: { code } }); const result = await run(payload()); assert.ok(result.error); assert.equal(result.message, undefined); assert.equal(calls.includes('/reference-prices'), false);
  }
  const { run } = setup({ throws: true }); assert.ok((await run(payload())).error);
});
test('admin loads all current prices beyond the API page limit without a daily filter', async () => {
  const calls = [];
  const records = Array.from({ length: 502 }, (_, index) => ({ id: String(index), species: index % 2 ? 'TIGER' : 'VANNAMEI', count_value: String(index + 1), price_per_kg: '310.50', market_location: index % 2 ? 'Nellore' : null, price_date: '2026-10-12' }));
  const query = {
    select: columns => { assert.match(columns, /id/); return query; },
    order: column => { assert.equal(column, 'id'); return query; },
    range: async (start, end) => { calls.push([start, end]); return { data: records.slice(start, end + 1), error: null }; },
  };
  const data = compile('../lib/reference-price-data.ts', {
    './auth': { requireAdmin: async () => ({ demo: false }) },
    './reference-price-input': inputs,
    './supabase/server': { createSupabaseServerClient: async () => ({ from: name => {
      if (name === 'current_reference_price_lists') return {
        select: columns => { assert.equal(columns, 'market_key'); return {
          eq: (column, value) => { assert.equal(column, 'species'); assert.equal(value, 'VANNAMEI'); return {
            order: column => { assert.equal(column, 'market_key'); return {
              range: async () => ({ data: [{ market_key: 'India' }, { market_key: 'Nellore' }, { market_key: 'Cleared market' }], error: null }),
            }; },
          }; },
        }; },
      };
      assert.equal(name, 'current_reference_shrimp_prices'); return query;
    } }) },
  });
  const result = await data.loadReferencePrices();
  assert.equal(result.rows.length, 502);
  assert.equal(result.rows[0].market, ''); assert.equal(result.rows[1].market, 'Nellore');
  assert.equal(result.rows[0].price_per_kg, 310.5);
  assert.deepEqual(result.markets, ['India', 'Nellore', 'Cleared market']);
  assert.deepEqual(calls, [[0, 499], [500, 999]]);
});
test('a load failure is not presented as an empty price list', async () => {
  const query = { select: () => query, eq: () => query, order: () => query, range: async () => ({ data: null, error: { code: '42501' } }) };
  const data = compile('../lib/reference-price-data.ts', {
    './auth': { requireAdmin: async () => ({ demo: false }) }, './reference-price-input': inputs,
    './supabase/server': { createSupabaseServerClient: async () => ({ from: () => query }) },
  });
  await assert.rejects(data.loadReferencePrices(), /Could not load shrimp prices/);
});

test('a market load failure does not silently omit cleared markets', async () => {
  const prices = { select: () => prices, order: () => prices, range: async () => ({ data: [], error: null }) };
  const markets = { select: () => markets, eq: () => markets, order: () => markets, range: async () => ({ data: null, error: { code: '42501' } }) };
  const data = compile('../lib/reference-price-data.ts', {
    './auth': { requireAdmin: async () => ({ demo: false }) }, './reference-price-input': inputs,
    './supabase/server': { createSupabaseServerClient: async () => ({ from: name => name === 'current_reference_price_lists' ? markets : prices }) },
  });
  await assert.rejects(data.loadReferencePrices(), /Could not load shrimp price markets/);
});

test('saving current prices does not depend on a browser price date', async () => {
  const { run, calls } = setup();
  assert.ok((await run(payload({ date: '2020-01-01' }))).message);
  assert.equal('p_date' in calls.find(call => call.name).params, false);
});

test('editor explains persistent prices, has no daily calendar and keeps Tiger hidden', () => {
  const { ReferencePricesEditor } = compile('../components/reference-prices-editor.tsx', {
    '@/app/(dashboard)/reference-prices/actions': { saveReferencePrices: async () => { throw Error('Rendering must not publish'); } },
    '@/lib/reference-price-input': inputs,
  });
  const { createElement } = require('react');
  const { renderToStaticMarkup } = require('react-dom/server');
  const html = renderToStaticMarkup(createElement(ReferencePricesEditor, {
    rows: [
      { ...before[0], species: 'VANNAMEI', market: 'India' },
      { ...before[1], species: 'TIGER', market: 'India' },
    ], markets: ['India', 'Cleared market'], demo: false,
  }));
  assert.match(html, /Saved prices stay in Today Prices until you update them/);
  assert.match(html, /value="430"/);
  assert.match(html, /<option value="Cleared market">Cleared market<\/option>/);
  assert.doesNotMatch(html, /type="date"|Open date|Tiger|value="370"/);
});
