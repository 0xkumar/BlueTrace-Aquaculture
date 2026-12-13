import 'dart:math' as math;

import '../data/pond_cycle_history_repository.dart';
import '../models/models.dart';

/// Recorded facts for one selected cycle. Current pond estimates and market
/// prices must never be used to reconstruct a historical cycle.
class CycleOverviewSummary {
  CycleOverviewSummary.fromArchive(
    PondCycleArchive archive, {
    DateTime? today,
  }) {
    final cycle = archive.cycle;
    final history = archive.history;
    stockingDate = cycle.stockingDate;
    final harvests = history.harvestRecords
        .where((row) => !row.revenueExcludedFromEstimate)
        .toList();
    final dates = harvests.map((row) => row.date).toList()..sort();
    harvestDate = cycle.harvestDate ?? (dates.isEmpty ? null : dates.last);
    final origin = cycle.cultureOriginDate ?? cycle.stockingDate;
    final end = cycle.isRunning
        ? (today ?? DateTime.now())
        : harvestDate ?? cycle.closedAt;
    final elapsed =
        end == null ||
            _calendar(origin).isAfter(_calendar(stockingDate)) ||
            _calendar(end).isBefore(_calendar(stockingDate))
        ? null
        : _calendar(end).difference(_calendar(origin)).inDays;
    doc = elapsed != null && elapsed >= 0 ? elapsed : null;
    totalPlStocked = cycle.totalSeed > 0 ? cycle.totalSeed : null;
    totalSurvival = _harvestCount(harvests, archive.totalHarvestKg);
    final feed = archive.totalFeedUsed;
    final harvested = archive.totalHarvestKg;
    fcr =
        !cycle.isRunning &&
            feed.isFinite &&
            feed >= 0 &&
            harvested.isFinite &&
            harvested > 0
        ? feed / harvested
        : null;

    final finances = history.financials;
    hasFinancialAccess = finances != null;
    if (finances == null) return;
    costsComplete = archive.costsComplete;
    revenueComplete = archive.revenueComplete;
    final amounts = <String, double>{
      for (final label in _treatmentLabels) label: 0,
    };
    final priced = <String, int>{
      for (final label in _treatmentLabels) label: 0,
    };
    final missingApplications = <String>{};
    var savedTreatmentTotal = 0.0;
    for (final application in history.applications) {
      final category = _category(application.category);
      final label = category ?? 'Other Expenses';
      if (category == null) hasUnclassifiedTreatments = true;
      final amount = _finite(application.amount);
      if (amount == null) {
        costsComplete = false;
        missingApplications.add(label);
        unknownCostCategories.add(label);
      } else {
        savedTreatmentTotal += amount;
        if (amounts.containsKey(label)) {
          amounts[label] = amounts[label]! + amount;
          priced[label] = priced[label]! + 1;
        }
      }
    }
    final classified = amounts.values.fold<double>(0, (a, b) => a + b);
    final applicationTotal = _finite(finances.applicationExpensesRupees);
    if (applicationTotal != null) {
      nurseryTreatmentAdjustment = _money(
        applicationTotal - savedTreatmentTotal,
      );
    }
    final missingFeed = history.feedEntries.any(
      (row) => row.quantityKg > 0 && _finite(row.costRupees) == null,
    );
    final feedIncomplete =
        missingFeed || (!archive.costsComplete && missingApplications.isEmpty);
    if (feedIncomplete) {
      costsComplete = false;
      unknownCostCategories.add('Total Feed Cost');
    }
    totalFeedCost = _finite(finances.totalFeedCostRupees);
    if (feedIncomplete &&
        totalFeedCost == 0 &&
        !history.feedEntries.any((row) => _finite(row.costRupees) != null)) {
      totalFeedCost = null;
    }
    plAndTransportCost = _finite(finances.seedAndTransportRupees);
    double? treatment(String label) =>
        (missingApplications.contains(label) || hasUnclassifiedTreatments) &&
            priced[label] == 0
        ? null
        : _money(amounts[label]!);
    probioticsCost = treatment('Total Probiotics Cost');
    mineralsCost = treatment('Total Minerals Cost');
    chemicalsCost = treatment('Total Chemicals Cost');
    supplementsCost = treatment('Total Supplements Cost');
    final manualOther = _finite(finances.otherManualExpensesRupees);
    otherExpenses = applicationTotal == null || manualOther == null
        ? null
        : _money(manualOther + applicationTotal - classified);
    if (missingApplications.contains('Other Expenses') && otherExpenses == 0) {
      otherExpenses = null;
    }
    if (hasUnclassifiedTreatments) {
      unknownCostCategories.add('Other Expenses');
      unknownCostCategories.addAll(_treatmentLabels);
    }
    if (applicationTotal == null) {
      costsComplete = false;
      unknownCostCategories.add('Other Expenses');
    }
    totalCycleExpenses =
        _finite(archive.totalExpenditure) ??
        _sumFinite([
          finances.seedAndTransportRupees,
          finances.otherManualExpensesRupees,
          finances.totalFeedCostRupees,
          finances.applicationExpensesRupees,
        ]);
    totalHarvestPrice = _finite(finances.realizedHarvestRevenueRupees);
    if (!revenueComplete &&
        totalHarvestPrice == 0 &&
        !harvests.any((row) => _finite(row.totalPriceRupees) != null)) {
      totalHarvestPrice = null;
    }
    if (totalFeedCost == null ||
        plAndTransportCost == null ||
        totalCycleExpenses == null) {
      costsComplete = false;
    }
    if (totalHarvestPrice == null) revenueComplete = false;
    if (costsComplete && revenueComplete) {
      profitLoss = _money(totalHarvestPrice! - totalCycleExpenses!);
    }
  }

  late final DateTime stockingDate;
  late final DateTime? harvestDate;
  late final int? doc, totalPlStocked, totalSurvival;
  late final double? fcr;
  bool hasFinancialAccess = false;
  bool costsComplete = false;
  bool revenueComplete = false;
  bool hasUnclassifiedTreatments = false;
  double nurseryTreatmentAdjustment = 0;
  final Set<String> unknownCostCategories = {};
  double? totalFeedCost,
      plAndTransportCost,
      probioticsCost,
      mineralsCost,
      chemicalsCost,
      supplementsCost,
      otherExpenses,
      totalHarvestPrice,
      totalCycleExpenses,
      profitLoss;

  int? get survivalCount => totalSurvival;
}

const _treatmentLabels = [
  'Total Probiotics Cost',
  'Total Minerals Cost',
  'Total Chemicals Cost',
  'Total Supplements Cost',
];

String? _category(String? value) => switch (value?.trim().toLowerCase()) {
  'probiotic' || 'probiotics' => 'Total Probiotics Cost',
  'mineral' || 'minerals' => 'Total Minerals Cost',
  'chemical' || 'chemicals' => 'Total Chemicals Cost',
  'supplement' || 'supplements' => 'Total Supplements Cost',
  'other' => 'Other Expenses',
  _ => null,
};

DateTime _calendar(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
double? _finite(double? value) =>
    value != null && value.isFinite ? value : null;
double _money(double value) => (value * 100).round() / 100;
double? _sumFinite(List<double> values) =>
    values.every((value) => value.isFinite)
    ? _money(values.fold<double>(0, (sum, value) => sum + value))
    : null;

int? _harvestCount(List<PondHarvestHistoryEntry> rows, double authoritativeKg) {
  if (!authoritativeKg.isFinite || authoritativeKg <= 0) return null;
  var kg = 0.0;
  var shrimp = 0.0;
  for (final row in rows) {
    if (!row.weightKg.isFinite || row.weightKg < 0) return null;
    if (row.weightKg == 0) continue;
    if (!row.countPerKg.isFinite || row.countPerKg <= 0) return null;
    kg += row.weightKg;
    shrimp += row.weightKg * row.countPerKg;
  }
  if (kg <= 0 ||
      !shrimp.isFinite ||
      (kg - authoritativeKg).abs() >
          math.max(.001, authoritativeKg.abs() * 1e-8)) {
    return null;
  }
  return shrimp.round();
}
