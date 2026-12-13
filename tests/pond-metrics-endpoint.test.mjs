import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const pondId = 'a4000000-0000-0000-0000-000000000001';
const source = fs.readFileSync(new URL('../supabase/functions/recalculate-pond-metrics/index.ts', import.meta.url), 'utf8')
  .replace(/^import .*;\n/, '').replace('(req: Request)', '(req)');

function endpoint({missingPond = false, countError = false, denied = false} = {}) {
  let handler;
  const calls = [];
  const client = {
    from(table) {
      const query = {
        select() { return query; }, eq() { return query; },
        gte(column, value) { assert.equal(column, 'sample_date'); assert.equal(value, '2026-01-01'); return query; },
        async maybeSingle() {
          return {data: missingPond ? null : {id: pondId, status: 'ACTIVE',
            stocking_date: '2026-01-01', total_stocked_pl: 10000,
            farms: {timezone: 'Asia/Kolkata'}}, error: null};
        },
        async limit() {
          assert.equal(table, 'count_samples');
          return {data: countError ? null : [{id: 'sample'}], error: countError ? {message: 'unavailable'} : null};
        },
      };
      return query;
    },
    async rpc(name, args) {
      calls.push({name, args});
      if (countError) return {error: {code: 'XX000', message: 'Count read failed inside calculation'}};
      return denied ? {error: {code: '42501', message: 'Not authorized for this pond'}}
        : {data: {estimated_biomass_kg: 250}, error: null};
    },
  };
  vm.runInNewContext(source, {
    Deno: {serve(fn) { handler = fn; }},
    authenticatedClient: async () => ({client}), options: () => null,
    json: (data, status = 200) => new Response(JSON.stringify(data), {status}),
    Response, Request, Intl, Date, SyntaxError,
  });
  return {calls, run: body => handler(new Request('https://example.invalid', {
    method: 'POST', body: typeof body === 'string' ? body : JSON.stringify(body),
  }))};
}

test('metric endpoint cannot recalculate another owners hidden pond', async () => {
  const api = endpoint({missingPond: true});
  assert.equal((await api.run({pondId})).status, 404);
  assert.equal(api.calls.length, 0);
});
test('metric endpoint propagates database authorization failure', async () => {
  const api = endpoint({denied: true});
  assert.equal((await api.run({pondId})).status, 403);
});
test('database calculation failures propagate without a successful response', async () => {
  const api = endpoint({countError: true});
  assert.equal((await api.run({pondId})).status, 400);
  assert.equal(api.calls.length, 1);
});
test('metric endpoint uses the authorized calculation RPC', async () => {
  const api = endpoint();
  const response = await api.run({pondId});
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {data: {estimated_biomass_kg: 250}});
  assert.equal(api.calls[0].name, 'recalculate_pond_metrics');
  assert.equal(api.calls[0].args.p_pond, pondId);
});
test('invalid IDs and malformed JSON are rejected', async () => {
  const api = endpoint();
  assert.equal((await api.run({pondId: 'invalid'})).status, 400);
  assert.equal((await api.run('{')).status, 400);
  assert.equal((await api.run('null')).status, 400);
  assert.equal(api.calls.length, 0);
});
