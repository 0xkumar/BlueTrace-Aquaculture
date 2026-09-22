import '../domain/pond_boundary.dart';

enum UserRole { farmer, buyer, hatchery, admin }

enum Species { vannamei, tiger }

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
  final int purchasedPl, bonusPl;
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
  });
  final DateTime date;
  final int session;
  final double quantityKg;
}

class PondApplicationHistoryEntry {
  const PondApplicationHistoryEntry({
    required this.date,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.amount,
  });
  final DateTime date;
  final String name, unit;
  final double quantity, amount;
}

class PondCountHistoryEntry {
  const PondCountHistoryEntry({
    required this.date,
    required this.count,
    this.expectedAbwG,
    this.performancePercent,
    this.growthStatus,
  });
  final DateTime date;
  final double count;
  final double? expectedAbwG, performancePercent;
  final String? growthStatus;
  double get averageBodyWeightG => 1000 / count;
}

class PondHistory {
  const PondHistory({
    required this.feedEntries,
    required this.applications,
    required this.counts,
  });
  final List<PondFeedHistoryEntry> feedEntries;
  final List<PondApplicationHistoryEntry> applications;
  final List<PondCountHistoryEntry> counts;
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
  final int? ruleVersion;
}
