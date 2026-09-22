import test from 'node:test';
import assert from 'node:assert/strict';
import {
  averageBodyWeightFromCount, biomassFromPopulation, recommendedFeed,
  countFreshness, growthBetweenSamples, harvestRevenue, DomainRuleError
} from '../packages/domain_rules/src/calculations.mjs';

test('count to ABW is deterministic', () => assert.equal(averageBodyWeightFromCount(50), 20));
test('biomass matches blueprint example', () => assert.equal(biomassFromPopulation({population:180000, averageBodyWeightG:20}), 3600));
test('feed recommendation requires explicit versioned rule input', () => assert.ok(Math.abs(recommendedFeed({biomassKg:3600, feedPercent:3.5}) - 126) < 1e-9));
test('missing feed rule fails closed', () => assert.throws(() => recommendedFeed({biomassKg:3600}), DomainRuleError));
test('count freshness respects eight day threshold', () => {
  assert.deepEqual(countFreshness({operationalDate:'2026-09-12', sampleDate:'2026-09-04'}), {ageDays:8,status:'VALID'});
  assert.deepEqual(countFreshness({operationalDate:'2026-09-12', sampleDate:'2026-09-03'}), {ageDays:9,status:'STALE'});
});
test('growth uses two samples', () => {
  const r=growthBetweenSamples({previousCount:60,currentCount:50,previousDate:'2026-09-02',currentDate:'2026-09-12'});
  assert.equal(r.days,10); assert.ok(Math.abs(r.dailyGrowthG - 0.3333333333) < 1e-8);
});
test('harvest revenue snapshot is exact numeric multiplication', () => assert.equal(harvestRevenue({weightKg:3820,pricePerKg:410}),1566200));
