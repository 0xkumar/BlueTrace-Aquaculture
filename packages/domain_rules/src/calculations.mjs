export class DomainRuleError extends Error {}

export function averageBodyWeightFromCount(countPerKg) {
  requirePositive(countPerKg, 'countPerKg');
  return 1000 / countPerKg;
}

export function biomassFromPopulation({ population, averageBodyWeightG }) {
  requireNonNegative(population, 'population');
  requirePositive(averageBodyWeightG, 'averageBodyWeightG');
  return population * averageBodyWeightG / 1000;
}

export function recommendedFeed({ biomassKg, feedPercent }) {
  requireNonNegative(biomassKg, 'biomassKg');
  if (feedPercent == null) throw new DomainRuleError('An approved feed rule is required.');
  if (feedPercent <= 0 || feedPercent > 100) throw new DomainRuleError('feedPercent must be > 0 and <= 100.');
  return biomassKg * (feedPercent / 100);
}

export function feedDerivedBiomass({ averageDailyFeedKg, feedPercent }) {
  requireNonNegative(averageDailyFeedKg, 'averageDailyFeedKg');
  if (feedPercent == null) throw new DomainRuleError('An approved feed rule is required.');
  if (feedPercent <= 0 || feedPercent > 100) throw new DomainRuleError('feedPercent must be > 0 and <= 100.');
  return averageDailyFeedKg / (feedPercent / 100);
}

export function countAgeDays({ operationalDate, sampleDate }) {
  const today = dateOnly(operationalDate);
  const sample = dateOnly(sampleDate);
  const ms = today.getTime() - sample.getTime();
  if (ms < 0) throw new DomainRuleError('Sample date cannot be in the future.');
  return Math.floor(ms / 86400000);
}

export function countFreshness({ operationalDate, sampleDate, maxAgeDays = 8 }) {
  const ageDays = countAgeDays({ operationalDate, sampleDate });
  return { ageDays, status: ageDays <= maxAgeDays ? 'VALID' : 'STALE' };
}

export function growthBetweenSamples({ previousCount, currentCount, previousDate, currentDate }) {
  const previousAbw = averageBodyWeightFromCount(previousCount);
  const currentAbw = averageBodyWeightFromCount(currentCount);
  const days = countAgeDays({ operationalDate: currentDate, sampleDate: previousDate });
  if (days <= 0) throw new DomainRuleError('Samples must be on different dates in chronological order.');
  const dailyGrowthG = (currentAbw - previousAbw) / days;
  return { previousAbw, currentAbw, days, dailyGrowthG, weeklyGrowthG: dailyGrowthG * 7 };
}

export function feedCost({ quantityKg, unitPrice }) {
  requireNonNegative(quantityKg, 'quantityKg');
  requireNonNegative(unitPrice, 'unitPrice');
  return quantityKg * unitPrice;
}

export function totalExpenditure({ seedCost = 0, feedCost = 0, applicationCost = 0, otherExpenses = 0 }) {
  for (const [key, value] of Object.entries({ seedCost, feedCost, applicationCost, otherExpenses })) requireNonNegative(value, key);
  return seedCost + feedCost + applicationCost + otherExpenses;
}

export function estimatedStockValue({ biomassKg, referencePricePerKg }) {
  requireNonNegative(biomassKg, 'biomassKg');
  requireNonNegative(referencePricePerKg, 'referencePricePerKg');
  return biomassKg * referencePricePerKg;
}

export function harvestRevenue({ weightKg, pricePerKg }) {
  requirePositive(weightKg, 'weightKg');
  requirePositive(pricePerKg, 'pricePerKg');
  return weightKg * pricePerKg;
}

function requirePositive(value, name) {
  if (!Number.isFinite(value) || value <= 0) throw new DomainRuleError(`${name} must be > 0.`);
}
function requireNonNegative(value, name) {
  if (!Number.isFinite(value) || value < 0) throw new DomainRuleError(`${name} must be >= 0.`);
}
function dateOnly(value) {
  const date = new Date(`${String(value).slice(0, 10)}T00:00:00Z`);
  if (Number.isNaN(date.getTime())) throw new DomainRuleError('Invalid date.');
  return date;
}
