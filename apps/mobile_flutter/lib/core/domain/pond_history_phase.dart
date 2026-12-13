import '../models/models.dart';
import 'pond_preparation.dart';

/// Selects the dated rows for a history section without changing saved records.
/// Stocking-day records always belong to cultivation, including backdated input.
PondHistory pondHistoryInPhase(
  PondHistory history, {
  required DateTime stockingDate,
  required bool preparation,
}) {
  bool includes(DateTime day) =>
      isPondPreparationDate(day, stockingDate) == preparation;
  final money = history.financials;
  return PondHistory(
    feedEntries: history.feedEntries.where((e) => includes(e.date)).toList(),
    applications: history.applications.where((e) => includes(e.date)).toList(),
    counts: history.counts.where((e) => includes(e.date)).toList(),
    feedDays: history.feedDays.where((e) => includes(e.date)).toList(),
    feedTransfers: history.feedTransfers
        .where((e) => includes(e.date))
        .toList(),
    trayChecks: history.trayChecks.where((e) => includes(e.date)).toList(),
    waterReports: history.waterReports.where((e) => includes(e.date)).toList(),
    vibrioReports: history.vibrioReports
        .where((e) => includes(e.date))
        .toList(),
    harvestRecords: history.harvestRecords
        .where((e) => includes(e.date))
        .toList(),
    // Preparation has no DOC or artificial running cycle. This also prevents
    // weekly tables from generating empty cultivation days under Preparation.
    cropCycles: preparation ? const [] : history.cropCycles,
    currentCropStartDate: preparation ? null : stockingDate,
    currentCultureOriginDate: preparation
        ? null
        : history.currentCultureOriginDate,
    financialError: history.financialError,
    unavailableSections: history.unavailableSections,
    // Preserve the authorized ledger metadata; the expense table totals its
    // selected rows. This view must not replace the cycle's financial ledger.
    financials: money == null
        ? null
        : PondFinancialHistory(
            seedAndTransportRupees: money.seedAndTransportRupees,
            otherManualExpensesRupees: money.otherManualExpensesRupees,
            totalFeedKg: money.totalFeedKg,
            totalFeedCostRupees: money.totalFeedCostRupees,
            applicationExpensesRupees: money.applicationExpensesRupees,
            realizedHarvestRevenueRupees: money.realizedHarvestRevenueRupees,
            expenses: money.expenses.where((e) => includes(e.date)).toList(),
            countPrices: money.countPrices,
            approvedFeedPercent: money.approvedFeedPercent,
            priceAsOf: money.priceAsOf,
            priceMarket: money.priceMarket,
            revenueReconciliationNote: money.revenueReconciliationNote,
            costsComplete: money.costsComplete,
            revenueComplete: money.revenueComplete,
            feedCostTransferRupees: money.feedCostTransferRupees,
            applicationCostTransferRupees: money.applicationCostTransferRupees,
            seedAndTransportTransferRupees:
                money.seedAndTransportTransferRupees,
            otherExpenseTransferRupees: money.otherExpenseTransferRupees,
          ),
  );
}
