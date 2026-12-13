import 'package:flutter/foundation.dart';

import '../data/pond_cycle_history_repository.dart';
import '../data/pond_overview_repository.dart';
import '../models/models.dart';
import 'cycle_overview_summary.dart';
import 'pond_organization.dart';

DateTime reportDay(DateTime date) => DateTime(date.year, date.month, date.day);

@immutable
class ReportPond {
  const ReportPond({
    required this.id,
    required this.name,
    this.areaSquareMeters,
  });
  factory ReportPond.fromJson(Map<String, dynamic> row) => ReportPond(
    id: row['id'] as String,
    name: row['name'] as String,
    areaSquareMeters: (row['area_square_meters'] as num?)?.toDouble(),
  );
  final String id, name;
  final double? areaSquareMeters;
}

@immutable
class ReportCycle {
  const ReportCycle({
    required this.pond,
    required this.cycle,
    required this.number,
  });
  final ReportPond pond;
  final PondCycle cycle;
  final int number;
  String get id => cycle.id;
  String get label =>
      '${pond.name} · Cycle $number (${cycle.stockingDate.year})';
  bool matchesSearch(String search) {
    var remaining = search.trim().toLowerCase();
    final cycleMatch = RegExp(r'\bcycle\s*#?\s*(\d+)\b').firstMatch(remaining);
    if (cycleMatch != null) {
      if (int.parse(cycleMatch.group(1)!) != number) return false;
      remaining = remaining.replaceFirst(cycleMatch.group(0)!, '');
    }
    final normalizedName = pond.name.toLowerCase().replaceAllMapped(
      RegExp(r'\b0+(\d+)'),
      (match) => match.group(1)!,
    );
    final pondMatch = RegExp(r'\bpond\s*#?\s*(\d+)\b').firstMatch(remaining);
    if (pondMatch != null) {
      final number = int.parse(pondMatch.group(1)!);
      final namedPond = RegExp(
        r'\bpond\s*#?\s*(\d+)\b',
      ).firstMatch(normalizedName);
      if (namedPond == null || int.parse(namedPond.group(1)!) != number) {
        return false;
      }
      remaining = remaining.replaceFirst(pondMatch.group(0)!, '');
    }
    remaining = remaining.replaceAllMapped(
      RegExp(r'\b0+(\d+)'),
      (m) => m.group(1)!,
    );
    final haystack = '$normalizedName cycle $number ${cycle.stockingDate.year}';
    return remaining
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .every(haystack.contains);
  }
}

@immutable
class ReportCatalog {
  ReportCatalog({
    required this.farmId,
    required this.farmName,
    required List<ReportPond> ponds,
    required List<ReportCycle> cycles,
  }) : ponds = List.unmodifiable(ponds),
       cycles = List.unmodifiable(cycles);
  factory ReportCatalog.fromJson(Map<String, dynamic> data) {
    final farm = Map<String, dynamic>.from(data['farm'] as Map);
    final ponds = (data['ponds'] as List)
        .map((row) => ReportPond.fromJson(Map<String, dynamic>.from(row)))
        .toList();
    final byId = {for (final pond in ponds) pond.id: pond};
    final grouped = <String, List<PondCycle>>{};
    for (final raw in data['cycles'] as List) {
      final row = Map<String, dynamic>.from(raw);
      if (!byId.containsKey(row['pond_id'])) {
        throw const FormatException(
          'A report cycle is outside the current farm.',
        );
      }
      grouped
          .putIfAbsent(row['pond_id'] as String, () => [])
          .add(PondCycle.fromRow(row));
    }
    final cycles = <ReportCycle>[];
    for (final entry in grouped.entries) {
      final numbers = yearlyPondCycleNumbers(entry.value);
      for (final cycle in entry.value) {
        cycles.add(
          ReportCycle(
            pond: byId[entry.key]!,
            cycle: cycle,
            number: numbers[cycle.id]!,
          ),
        );
      }
    }
    cycles.sort((a, b) {
      final date = b.cycle.stockingDate.compareTo(a.cycle.stockingDate);
      return date != 0 ? date : a.id.compareTo(b.id);
    });
    if (cycles.map((c) => c.id).toSet().length != cycles.length) {
      throw const FormatException(
        'Duplicate cycle records could not be verified.',
      );
    }
    return ReportCatalog(
      farmId: farm['id'] as String,
      farmName: farm['name'] as String,
      ponds: ponds,
      cycles: cycles,
    );
  }
  final String farmId, farmName;
  final List<ReportPond> ponds;
  final List<ReportCycle> cycles;
  List<PondBlock> populatedBlocks(List<PondBlock> blocks) {
    final accessible = ponds.map((p) => p.id).toSet();
    return blocks
        .where((b) => b.pondIds.intersection(accessible).isNotEmpty)
        .toList();
  }
}

@immutable
class ReportFilters {
  ReportFilters({
    this.from,
    this.to,
    Set<String> blocks = const {},
    Set<String> ponds = const {},
  }) : blocks = Set.unmodifiable(blocks),
       ponds = Set.unmodifiable(ponds);
  final DateTime? from, to;
  final Set<String> blocks, ponds;
  factory ReportFilters.fromJson(Map<String, dynamic> json) => ReportFilters(
    from: DateTime.tryParse(json['from'] as String? ?? ''),
    to: DateTime.tryParse(json['to'] as String? ?? ''),
    blocks: Set<String>.from(json['blocks'] as List? ?? const []),
    ponds: Set<String>.from(json['ponds'] as List? ?? const []),
  );
  Map<String, dynamic> toJson() => {
    'from': from == null
        ? null
        : reportDay(from!).toIso8601String().split('T').first,
    'to': to == null ? null : reportDay(to!).toIso8601String().split('T').first,
    'blocks': blocks.toList()..sort(),
    'ponds': ponds.toList()..sort(),
  };
  bool includes(
    ReportCycle entry,
    List<PondBlock> availableBlocks, {
    bool ignorePonds = false,
  }) {
    final stocked = reportDay(entry.cycle.stockingDate);
    if (from != null && stocked.isBefore(reportDay(from!))) return false;
    if (to != null && stocked.isAfter(reportDay(to!))) return false;
    if (blocks.isNotEmpty &&
        !availableBlocks.any(
          (b) => blocks.contains(b.id) && b.pondIds.contains(entry.pond.id),
        )) {
      return false;
    }
    return ignorePonds || ponds.isEmpty || ponds.contains(entry.pond.id);
  }

  bool get hasFilters =>
      from != null || to != null || blocks.isNotEmpty || ponds.isNotEmpty;
}

@immutable
class SavedCycleReport {
  const SavedCycleReport({
    required this.id,
    required this.name,
    required this.cycleIds,
    required this.updatedAt,
    this.viewedAt,
    this.filters,
    this.searchQuery = '',
  });
  factory SavedCycleReport.fromJson(Map<String, dynamic> row) =>
      SavedCycleReport(
        id: row['id'] as String,
        name: row['name'] as String,
        cycleIds: List.unmodifiable((row['cycle_ids'] as List).cast<String>()),
        updatedAt: DateTime.parse(row['updated_at'] as String),
        viewedAt: DateTime.tryParse(row['viewed_at'] as String? ?? ''),
        filters: row['filters'] is Map
            ? ReportFilters.fromJson(
                Map<String, dynamic>.from(row['filters'] as Map),
              )
            : null,
        searchQuery: (row['filters'] as Map?)?['search'] as String? ?? '',
      );
  final String id, name;
  final List<String> cycleIds;
  final DateTime updatedAt;
  final DateTime? viewedAt;
  final ReportFilters? filters;
  final String searchQuery;
  SavedCycleReport withEditorSettings(
    ReportFilters filters,
    String searchQuery,
  ) => SavedCycleReport(
    id: id,
    name: name,
    cycleIds: cycleIds,
    updatedAt: updatedAt,
    viewedAt: viewedAt,
    filters: filters,
    searchQuery: searchQuery,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'cycle_ids': cycleIds,
    'updated_at': updatedAt.toIso8601String(),
    'viewed_at': viewedAt?.toIso8601String(),
    if (filters != null)
      'filters': {...filters!.toJson(), 'search': searchQuery},
  };
}

@immutable
class ReportCycleResult {
  const ReportCycleResult({required this.entry, required this.archive});
  final ReportCycle entry;
  final PondCycleArchive archive;
  CycleOverviewSummary summaryAt(DateTime generatedAt) =>
      CycleOverviewSummary.fromArchive(archive, today: generatedAt);

  List<PondHarvestHistoryEntry> get harvests =>
      archive.history.harvestRecords
          .where((h) => !h.revenueExcludedFromEstimate)
          .toList()
        ..sort((a, b) {
          final date = a.date.compareTo(b.date);
          if (date != 0) return date;
          if (a.createdAt != null && b.createdAt != null) {
            final created = a.createdAt!.compareTo(b.createdAt!);
            if (created != 0) return created;
          }
          return a.isPartial == b.isPartial
              ? 0
              : a.isPartial
              ? -1
              : 1;
        });

  List<ReportHarvest> get harvestDetails {
    var partial = 0, full = 0;
    final rows = harvests;
    return [
      for (var i = 0; i < rows.length; i++)
        ReportHarvest(
          record: rows[i],
          label: rows[i].isPartial
              ? 'Partial ${++partial}'
              : 'Full Harvest${++full > 1 ? ' $full' : ''}',
          // A partial removal alone cannot establish standing biomass. The
          // final row can carry the completed cycle's recorded harvest FCR.
          fcr: i == rows.length - 1 && !rows[i].isPartial
              ? CycleOverviewSummary.fromArchive(archive).fcr
              : null,
        ),
    ];
  }

  List<ReportCost> get productionCosts {
    final f = archive.history.financials;
    final feedUnknown = archive.history.feedEntries.any(
      (row) => row.quantityKg > 0 && row.costRupees == null,
    );
    final treatmentUnknown = archive.history.applications.any(
      (row) => row.amount == null,
    );
    return [
      ReportCost(
        'Total Feed',
        feedUnknown && f?.totalFeedCostRupees == 0
            ? null
            : f?.totalFeedCostRupees,
      ),
      ReportCost('PL & Transport', f?.seedAndTransportRupees),
      ReportCost(
        'Treatment & Medicine',
        treatmentUnknown && f?.applicationExpensesRupees == 0
            ? null
            : f?.applicationExpensesRupees,
      ),
      ReportCost('Other Expenses', f?.otherManualExpensesRupees),
    ];
  }

  double? get costs => archive.totalExpenditure;
  double? get sales {
    final f = archive.history.financials;
    if (f == null) return null;
    final harvests = archive.history.harvestRecords
        .where((h) => !h.revenueExcludedFromEstimate)
        .toList();
    if (!archive.revenueComplete &&
        harvests.isNotEmpty &&
        harvests.every((h) => h.totalPriceRupees == null)) {
      return null;
    }
    return f.realizedHarvestRevenueRupees;
  }

  double? get balance =>
      sales == null || costs == null ? null : sales! - costs!;
}

@immutable
class ReportCost {
  const ReportCost(this.label, this.amount);
  final String label;
  final double? amount;
}

@immutable
class ReportHarvest {
  const ReportHarvest({required this.record, required this.label, this.fcr});
  final PondHarvestHistoryEntry record;
  final String label;
  final double? fcr;
}

@immutable
class ReportContribution {
  const ReportContribution({
    required this.cycle,
    required this.quantity,
    required this.amount,
  });
  final ReportCycle cycle;
  final double quantity;
  final double? amount;
}

@immutable
class ReportBreakdown {
  ReportBreakdown(this.name, List<ReportContribution> rows)
    : rows = List.unmodifiable(rows);
  final String name;
  final List<ReportContribution> rows;
  double get quantity => rows.fold(0, (s, r) => s + r.quantity);
  double? get amount => rows.every((r) => r.amount == null)
      ? null
      : rows.fold<double>(0, (s, r) => s + (r.amount ?? 0));
  bool get incomplete => rows.any((r) => r.amount == null);
}

@immutable
class CycleReportResult {
  CycleReportResult({
    required this.farmId,
    required this.farmName,
    required this.generatedAt,
    required List<ReportCycleResult> cycles,
    this.unavailable = 0,
    this.name,
    this.savedId,
    this.selectionCriteria,
  }) : cycles = List.unmodifiable(cycles);
  final String farmId, farmName;
  final DateTime generatedAt;
  final List<ReportCycleResult> cycles;
  final int unavailable;
  final String? name, savedId, selectionCriteria;
  CycleReportResult withSelectionCriteria(String? criteria) =>
      CycleReportResult(
        farmId: farmId,
        farmName: farmName,
        generatedAt: generatedAt,
        cycles: cycles,
        unavailable: unavailable,
        name: name,
        savedId: savedId,
        selectionCriteria: criteria,
      );

  List<String> get cycleIds => cycles.map((c) => c.entry.id).toList();
  int get pondCount => cycles.map((c) => c.entry.pond.id).toSet().length;
  int get running => cycles.where((c) => c.archive.cycle.isRunning).length;
  double get feedKg => cycles.fold(0, (s, c) => s + c.archive.totalFeedUsed);
  double get harvestKg =>
      cycles.fold(0, (s, c) => s + c.archive.totalHarvestKg);
  double? get costs => cycles.every((c) => c.costs == null)
      ? null
      : cycles.fold<double>(0, (s, c) => s + (c.costs ?? 0));
  double? get sales => cycles.every((c) => c.sales == null)
      ? null
      : cycles.fold<double>(0, (s, c) => s + (c.sales ?? 0));
  double? get balance =>
      sales == null || costs == null ? null : sales! - costs!;
  bool get incompleteCosts =>
      cycles.any((c) => c.costs == null || !c.archive.costsComplete);
  bool get incompleteSales =>
      cycles.any((c) => c.sales == null || !c.archive.revenueComplete);
  double? get fcr {
    if (cycles.isEmpty ||
        cycles.any((c) => c.summaryAt(generatedAt).fcr == null) ||
        harvestKg <= 0) {
      return null;
    }
    return feedKg / harvestKg;
  }

  List<ReportCost> get productionCosts {
    final rows = cycles.map((c) => c.productionCosts).toList();
    return [
      for (var i = 0; i < 4; i++)
        ReportCost(
          const [
            'Total Feed',
            'PL & Transport',
            'Treatment & Medicine',
            'Other Expenses',
          ][i],
          rows.isEmpty || rows.every((row) => row[i].amount == null)
              ? null
              : rows.fold<double>(0, (sum, row) => sum + (row[i].amount ?? 0)),
        ),
    ];
  }

  List<ReportBreakdown> feedProductsFor(String cycleId) => [
    for (final product in feedProducts)
      if (product.rows.any((row) => row.cycle.id == cycleId))
        ReportBreakdown(
          product.name,
          product.rows.where((row) => row.cycle.id == cycleId).toList(),
        ),
  ];
  List<ReportBreakdown> get feedProducts {
    final grouped = <String, List<ReportContribution>>{};
    void add(String name, ReportCycle cycle, double quantity, double? amount) {
      if (quantity.abs() < .00001 && (amount ?? 0).abs() < .00001) return;
      grouped
          .putIfAbsent(name, () => [])
          .add(
            ReportContribution(
              cycle: cycle,
              quantity: quantity,
              amount: amount,
            ),
          );
    }

    for (final result in cycles) {
      final archive = result.archive, entry = result.entry;
      final through = archive.cycle.previousFeedThrough;
      var priorCost = 0.0;
      var priorUnknown = false;
      for (final feed in archive.history.feedEntries) {
        if (through != null &&
            !reportDay(feed.date).isAfter(reportDay(through))) {
          priorCost += feed.costRupees ?? 0;
          priorUnknown |= feed.costRupees == null;
        } else {
          add(
            feed.productName?.trim().isNotEmpty == true
                ? feed.productName!
                : 'Feed product not recorded',
            entry,
            feed.quantityKg,
            feed.costRupees,
          );
        }
      }
      if (archive.cycle.previousFeedKg != 0 || priorCost != 0) {
        add(
          'Earlier recorded feed',
          entry,
          archive.cycle.previousFeedKg,
          priorUnknown || priorCost == 0 ? null : priorCost,
        );
      }
      final physical =
          archive.cycle.previousFeedKg +
          archive.history.feedEntries
              .where(
                (f) =>
                    through == null ||
                    reportDay(f.date).isAfter(reportDay(through)),
              )
              .fold<double>(0, (s, f) => s + f.quantityKg);
      final allocated = archive.totalFeedUsed - physical;
      final transferCost = archive.history.financials?.feedCostTransferRupees;
      add('Allocated nursery feed', entry, allocated, transferCost);
    }
    return grouped.entries.map((e) => ReportBreakdown(e.key, e.value)).toList();
  }

  List<ReportBreakdown> get expenses {
    final grouped = <String, List<ReportContribution>>{};
    void add(String name, ReportCycle cycle, double? amount) => grouped
        .putIfAbsent(name, () => [])
        .add(ReportContribution(cycle: cycle, quantity: 0, amount: amount));
    for (final result in cycles) {
      final f = result.archive.history.financials, entry = result.entry;
      add('Feed used', entry, f?.totalFeedCostRupees);
      add('Seed & transport', entry, f?.seedAndTransportRupees);
      add('Treatments', entry, f?.applicationExpensesRupees);
      if (f == null) {
        add('Other expenses', entry, null);
        continue;
      }
      var physicalOther = 0.0;
      for (final expense in f.expenses) {
        final category = expense.category.toLowerCase();
        if (category.contains('transport') ||
            category.contains('seed') ||
            category.contains('postlarv') ||
            category.contains('pl purchase')) {
          continue;
        }
        physicalOther += expense.amountRupees;
        add(expense.category, entry, expense.amountRupees);
      }
      final residual = f.otherManualExpensesRupees - physicalOther;
      if (residual.abs() > .005) {
        add('Other / allocated expenses', entry, residual);
      }
    }
    return grouped.entries.map((e) => ReportBreakdown(e.key, e.value)).toList();
  }

  List<String> get notes {
    final messages = <String>[];
    if (unavailable > 0) {
      messages.add(
        '$unavailable saved cycles are no longer accessible and were excluded.',
      );
    }
    if (running > 0) {
      messages.add(
        '$running running cycles included. Sales, costs and balance are recorded to date, not final profit.',
      );
    }
    for (final result in cycles) {
      final label = result.entry.label;
      if (result.costs == null) {
        messages.add(
          '$label: financial records are unavailable or access is restricted.',
        );
      } else if (!result.archive.costsComplete) {
        messages.add(
          '$label: some feed or treatment costs are missing. Recorded totals exclude missing amounts.',
        );
      }
      if (!result.archive.revenueComplete) {
        messages.add(
          '$label: one or more harvest sale amounts are not recorded.',
        );
      }
      if (result.archive.history.unavailableSections.isNotEmpty) {
        messages.add('$label: some history sections are unavailable.');
      }
    }
    if (cycles.any((c) => c.archive.transfers.isNotEmpty)) {
      messages.add(
        'Nursery allocations follow the saved cycle ledger. Source costs/feed are reduced and destination costs/feed increased; internal allocations cancel when both cycles are selected.',
      );
    }
    messages.add(
      'Feed costs come from recorded consumption, not Store purchases. Shared bills must already be allocated to cycles; unrecorded or unallocated farm costs are not included.',
    );
    messages.add(
      'FCR is recorded feed divided by total harvested biomass for completed cycles, including partial harvests. Combined FCR is weighted by harvested biomass and is shown only when every included cycle is completed. Partial-harvest and running-cycle FCR are unavailable without verified standing biomass.',
    );
    messages.add(
      'Stocking filters find cycles. Totals include their full records, including every distinct partial and final harvest.',
    );
    messages.add('This report uses records available at the time shown above.');
    return messages;
  }
}
