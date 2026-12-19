import '../domain/pond_boundary.dart';

enum UserRole { farmer, buyer, hatchery, admin, technician }

enum Species { vannamei, tiger }

/// Current product availability. Keep legacy species readable for history and
/// retain their calculation rules for a future release.
abstract final class SpeciesPolicy {
  static const enabled = [Species.vannamei];

  static void requireEnabled(Species species) {
    if (!enabled.contains(species)) {
      throw const FormatException(
        'Only Vannamei shrimp is supported currently.',
      );
    }
  }
}

enum DataStatus {
  unstocked,
  countNotDue,
  countOptional,
  good,
  warning,
  stale,
  missing,
}

class PondSummary {
  const PondSummary({
    required this.id,
    required this.name,
    required this.species,
    required this.doc,
    required this.todayFeedKg,
    required this.latestCount,
    required this.countAgeDays,
    required this.estimatedBiomassKg,
    required this.status,
    this.boundary,
    this.areaSquareMeters,
    this.locationUpdatedAt,
    this.farmId,
    this.purchasedPl = 0,
    this.bonusPl = 0,
    this.checkTrayCount = 0,
    this.cycleClosed = false,
    this.cultureStartDate,
    this.closedAt,
    this.preparationRecordCount = 0,
    this.preparationCostRupees,
  });
  final String id, name;
  final Species species;
  final int doc;
  final double todayFeedKg;
  final double? latestCount;
  final int? countAgeDays;
  final double? estimatedBiomassKg;
  final DataStatus status;
  final PondBoundary? boundary;
  final double? areaSquareMeters;
  final DateTime? locationUpdatedAt;
  final String? farmId;
  final int purchasedPl, bonusPl, checkTrayCount;
  final bool cycleClosed;

  /// The day this physical pond's crop started. A nursery transfer can retain
  /// an older DOC origin while starting in this pond on the shifting date.
  final DateTime? cultureStartDate;
  final DateTime? closedAt;
  final int preparationRecordCount;
  final double? preparationCostRupees;

  bool get isPreparing =>
      (cycleClosed || !isStocked) && preparationRecordCount > 0;

  /// A crop stocked today is DOC 0, so age alone cannot imply no stocking.
  bool get isStocked =>
      cultureStartDate != null || purchasedPl + bonusPl > 0 || doc > 0;
}

class FarmerIdentity {
  const FarmerIdentity({required this.name, required this.farmName});
  final String name, farmName;
}

class PondFeedHistoryEntry {
  const PondFeedHistoryEntry({
    required this.date,
    required this.session,
    required this.quantityKg,
    this.label,
    this.productName,
    this.unitPriceRupees,
    this.costRupees,
  });
  final String? label;
  final String? productName;
  final double? unitPriceRupees, costRupees;
  String get displayLabel => label ?? 'Feed $session';
  final DateTime date;
  final int session;
  final double quantityKg;
}

/// Feed allocated with a nursery-to-pond transfer. It is distinct from feed
/// physically recorded on a pond's daily feed sheet.
class PondFeedTransferHistoryEntry {
  const PondFeedTransferHistoryEntry({
    required this.date,
    required this.otherPondName,
    required this.incoming,
    required this.feedKg,
    this.cropId,
    this.shiftedPl,
    this.sourceRemainingPlBefore,
  });

  final DateTime date;
  final String otherPondName;
  final bool incoming;
  final double feedKg;
  final String? cropId;
  final int? shiftedPl;
  final int? sourceRemainingPlBefore;

  double? get remainingFraction =>
      shiftedPl == null ||
          sourceRemainingPlBefore == null ||
          sourceRemainingPlBefore! <= 0
      ? null
      : (sourceRemainingPlBefore! - shiftedPl!) / sourceRemainingPlBefore!;
}

class PondApplicationHistoryEntry {
  const PondApplicationHistoryEntry({
    this.id,
    required this.date,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.amount,
    this.productType,
    this.category,
    this.notes,
  });
  final DateTime date;
  final String? id;
  final String name, unit;
  final double? quantity, amount;
  final String? productType, notes;

  /// Store category captured with the selected cycle's application record.
  final String? category;

  String get detailLabel {
    final value = quantity;
    final parts = <String>[
      if (productType == 'POWDER') 'Powder',
      if (productType == 'LIQUID') 'Liquid',
      if (value != null)
        '${value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '')} $unit',
    ];
    return parts.isEmpty ? 'Quantity not recorded' : parts.join(' · ');
  }
}

class PondCountHistoryEntry {
  const PondCountHistoryEntry({
    required this.date,
    required this.count,
    this.sampleWeight,
    this.sampleQuantity,
    this.notes,
  });
  final DateTime date;
  final double count;
  final double? sampleWeight, sampleQuantity;
  final String? notes;
  double get averageBodyWeightG => 1000 / count;
}

class PondFeedDayHistoryEntry {
  const PondFeedDayHistoryEntry({
    required this.date,
    required this.feedingTime,
    required this.fasting,
    required this.notes,
  });
  final DateTime date;
  final String? feedingTime;
  final bool fasting;
  final String notes;
}

class PondTrayHistoryEntry {
  const PondTrayHistoryEntry({
    this.feedingAt,
    this.checkingAt,
    required this.readings,
    this.feedingDate,
    this.feedNumber,
    this.checkAfterMinutes,
  });
  final DateTime? feedingAt, checkingAt, feedingDate;
  final int? feedNumber, checkAfterMinutes;
  final List<String> readings;
  DateTime get date => feedingDate ?? checkingAt!.toLocal();
  factory PondTrayHistoryEntry.fromJson(Map<String, dynamic> row) =>
      PondTrayHistoryEntry(
        feedingAt: DateTime.tryParse(row['feeding_at'] as String? ?? ''),
        checkingAt: DateTime.tryParse(row['checking_at'] as String? ?? ''),
        feedingDate: DateTime.tryParse(row['feeding_date'] as String? ?? ''),
        feedNumber: (row['feed_number'] as num?)?.toInt(),
        checkAfterMinutes: (row['check_after_minutes'] as num?)?.toInt(),
        readings: List<String>.from(row['readings'] as List),
      );
}

class PondWaterHistoryEntry {
  const PondWaterHistoryEntry({
    required this.date,
    required this.measurements,
    required this.notes,
    this.daysOfCulture,
    this.shrimpDistress,
    this.ammoniaBasis,
    this.nitriteBasis,
  });
  final DateTime date;
  final Map<String, double> measurements;
  final String notes;
  final int? daysOfCulture;
  final bool? shrimpDistress;
  final String? ammoniaBasis, nitriteBasis;
}

class PondVibrioHistoryEntry {
  const PondVibrioHistoryEntry({
    required this.date,
    required this.yellowColonies,
    required this.greenColonies,
    required this.totalVibrioCount,
    required this.totalBacteriaCount,
    required this.notes,
  });
  final DateTime date;
  final double yellowColonies, greenColonies, totalVibrioCount;
  final double? totalBacteriaCount;
  final String notes;
}

class PondStockingHistoryEntry {
  const PondStockingHistoryEntry({
    required this.stockingDate,
    required this.supplierName,
    required this.sourceKind,
    required this.purchasedPl,
    required this.bonusPl,
  });
  final DateTime stockingDate;
  final String supplierName, sourceKind;
  final int purchasedPl, bonusPl;
}

class PondCropHistoryEntry {
  const PondCropHistoryEntry({
    this.batchMonth,
    this.cultureOriginDate,
    required this.stockingDate,
    required this.closedAt,
    required this.stockings,
  });
  final DateTime stockingDate;
  final DateTime? closedAt, cultureOriginDate;
  final List<PondStockingHistoryEntry> stockings;
  final DateTime? batchMonth;
}

class PondHarvestHistoryEntry {
  const PondHarvestHistoryEntry({
    this.id,
    this.revision,
    this.cropId,
    required this.date,
    required this.isPartial,
    required this.weightKg,
    required this.countPerKg,
    required this.notes,
    this.createdAt,
    this.pricePerKg,
    this.totalPriceRupees,
    this.buyerName,
    this.source = 'POND_RECORD',
    this.status,
    this.revenueExcludedFromEstimate = false,
  });
  final DateTime date;
  final String? id, revision, cropId;
  final DateTime? createdAt;
  final bool isPartial;
  final double weightKg, countPerKg;
  final double? pricePerKg, totalPriceRupees;
  final String? buyerName;
  final String notes;
  final String source;
  final String? status;
  final bool revenueExcludedFromEstimate;
}

class PondExpenseHistoryEntry {
  const PondExpenseHistoryEntry({
    required this.date,
    required this.category,
    required this.description,
    required this.amountRupees,
    this.dailyInputType,
  });
  final DateTime date;
  final String category;
  final String? description;
  final double amountRupees;
  final String? dailyInputType;
}

class PondFinancialHistory {
  const PondFinancialHistory({
    required this.seedAndTransportRupees,
    required this.otherManualExpensesRupees,
    required this.totalFeedKg,
    required this.totalFeedCostRupees,
    required this.applicationExpensesRupees,
    required this.realizedHarvestRevenueRupees,
    required this.expenses,
    required this.countPrices,
    this.approvedFeedPercent,
    this.priceAsOf,
    this.priceMarket,
    this.revenueReconciliationNote,
    this.costsComplete,
    this.revenueComplete,
    this.feedCostTransferRupees = 0,
    this.applicationCostTransferRupees = 0,
    this.seedAndTransportTransferRupees = 0,
    this.otherExpenseTransferRupees = 0,
  });
  final double seedAndTransportRupees, otherManualExpensesRupees;
  final double totalFeedKg, totalFeedCostRupees;
  final double applicationExpensesRupees, realizedHarvestRevenueRupees;
  final List<PondExpenseHistoryEntry> expenses;
  final Map<double, double> countPrices;
  final double? approvedFeedPercent;
  final DateTime? priceAsOf;
  final String? priceMarket;
  final String? revenueReconciliationNote;

  /// Completeness reported by the saved cycle ledger, when available.
  final bool? costsComplete, revenueComplete;

  /// Signed amounts already included in the four net expense totals above.
  /// Positive amounts were carried in; negative amounts were transferred out.
  final double feedCostTransferRupees;
  final double applicationCostTransferRupees;
  final double seedAndTransportTransferRupees;
  final double otherExpenseTransferRupees;
}

class PondHistory {
  const PondHistory({
    required this.feedEntries,
    required this.applications,
    required this.counts,
    this.feedDays = const [],
    this.feedTransfers = const [],
    this.trayChecks = const [],
    this.waterReports = const [],
    this.vibrioReports = const [],
    this.cropCycles = const [],
    this.harvestRecords = const [],
    this.currentCropStartDate,
    this.currentCultureOriginDate,
    this.financials,
    this.financialError,
    this.unavailableSections = const [],
  });
  final List<PondFeedHistoryEntry> feedEntries;
  final List<PondApplicationHistoryEntry> applications;
  final List<PondCountHistoryEntry> counts;
  final List<PondFeedDayHistoryEntry> feedDays;
  final List<PondFeedTransferHistoryEntry> feedTransfers;
  final List<PondTrayHistoryEntry> trayChecks;
  final List<PondWaterHistoryEntry> waterReports;
  final List<PondVibrioHistoryEntry> vibrioReports;
  final List<PondCropHistoryEntry> cropCycles;
  final List<PondHarvestHistoryEntry> harvestRecords;

  /// Stocking date of the latest crop, including a closed crop.
  final DateTime? currentCropStartDate;

  /// Original culture start for a pond populated by nursery shifting.
  /// The physical stocking/shift date remains [currentCropStartDate].
  final DateTime? currentCultureOriginDate;
  final PondFinancialHistory? financials;
  final String? financialError;

  /// History sections that need a newer database schema before they can load.
  final List<String> unavailableSections;
}

class ActivityEvent {
  const ActivityEvent({
    required this.title,
    required this.detail,
    required this.time,
    required this.kind,
  });
  final String title, detail, time, kind;
}

class BuyerSummary {
  const BuyerSummary({
    required this.id,
    required this.companyName,
    required this.location,
    required this.mobile,
    required this.rating,
    required this.species,
    required this.updatedLabel,
    required this.prices,
  });
  final String id, companyName, location, updatedLabel;
  final String mobile;
  final double rating;
  final List<Species> species;
  final Map<int, double> prices;
}

class HatcherySummary {
  const HatcherySummary({
    required this.id,
    required this.companyName,
    required this.location,
    required this.mobile,
    required this.rating,
    required this.availability,
    required this.updatedLabel,
  });
  final String id, companyName, location, mobile, updatedLabel;
  final double rating;
  final Map<Species, bool> availability;
}

class DealSummary {
  const DealSummary({
    required this.id,
    required this.pondName,
    required this.counterparty,
    required this.status,
    required this.count,
    required this.price,
  });
  final String id, pondName, counterparty, status;
  final double count, price;
}

class SeedAgreementSummary {
  const SeedAgreementSummary({
    required this.id,
    required this.counterparty,
    required this.species,
    required this.purchasedSeed,
    required this.bonusSeed,
    required this.status,
  });
  final String id, counterparty, status;
  final Species species;
  final int purchasedSeed, bonusSeed;
}

class FeedProductInfo {
  const FeedProductInfo({required this.id, required this.label});
  final String id, label;
}

class ApplicationCatalogInfo {
  const ApplicationCatalogInfo({
    required this.id,
    required this.name,
    required this.defaultUnit,
  });
  final String id, name, defaultUnit;
}

class HarvestSummary {
  const HarvestSummary({
    required this.id,
    required this.pondName,
    required this.counterparty,
    required this.status,
    required this.harvestDate,
  });
  final String id, pondName, counterparty, status, harvestDate;
}

class PondInsightsData {
  const PondInsightsData({
    required this.calculatedAt,
    required this.averageDailyFeedKg,
    required this.estimatedBiomassKg,
    required this.estimatedPopulation,
    required this.averageBodyWeightG,
    required this.feedPercent,
    required this.feedWindowDays,
    required this.estimatedSurvivalPercent,
    required this.dailyGrowthG,
    required this.weeklyGrowthG,
    required this.fcr,
    required this.feedCost,
    required this.applicationCost,
    required this.otherExpenses,
    required this.totalExpenditure,
    required this.estimatedStockValue,
    required this.ruleVersion,
    this.totalFeedKg,
    this.totalFeedComplete = true,
    this.totalStockedPl,
    this.availablePl,
    this.shiftedPl,
    this.estimateMethod,
    this.countSampleDate,
    this.estimateBasisDate,
    this.feedDate,
    this.fcrBasisDate,
    this.fcrFrozen = false,
    this.plCost,
    this.transportationCost,
    this.valuationCount,
    this.valuationPricePerKg,
  });
  final DateTime? calculatedAt;
  final double? averageDailyFeedKg,
      estimatedBiomassKg,
      estimatedSurvivalPercent;
  final int? estimatedPopulation, feedWindowDays;
  final double? averageBodyWeightG, feedPercent;
  final double? dailyGrowthG, weeklyGrowthG, fcr;
  final double? feedCost, applicationCost, otherExpenses, totalExpenditure;
  final double? estimatedStockValue;
  final double? plCost, transportationCost;

  // Financials groups transportation with PL while preserving ledger amounts.
  double? get plAndTransportationCost =>
      plCost == null || transportationCost == null
      ? null
      : plCost! + transportationCost!;
  double? get otherExpensesExcludingTransportation =>
      otherExpenses == null || transportationCost == null
      ? null
      : otherExpenses! - transportationCost!;

  /// Count and rate selected by the same policy as [estimatedStockValue].
  final double? valuationCount, valuationPricePerKg;
  final int? ruleVersion;
  final double? totalFeedKg;
  final bool totalFeedComplete;
  final int? totalStockedPl, availablePl, shiftedPl;
  final String? estimateMethod;
  final DateTime? countSampleDate;

  /// Calendar dates of the biological estimate and the daily feed used.
  /// These can precede the timestamp when a retained estimate was read.
  final DateTime? estimateBasisDate, feedDate;
  final DateTime? fcrBasisDate;
  final bool fcrFrozen;
}
