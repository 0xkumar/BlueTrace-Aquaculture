import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/domain/cycle_report.dart';
import 'package:aqualedger_mobile/core/domain/pond_organization.dart';

ReportCatalog reportsCatalog({int count = 100}) => ReportCatalog.fromJson({
  'farm': {'id': 'farm', 'name': 'Blue Pond Farm'},
  'ponds': [
    for (var i = 1; i <= count; i++)
      {
        'id': 'p$i',
        'name': 'Pond ${i.toString().padLeft(2, '0')}',
        'area_square_meters': 4046.86,
      },
  ],
  'cycles': [
    for (var i = 1; i <= count; i++)
      {
        'id': 'c$i',
        'pond_id': 'p$i',
        'stocking_date': i <= 50 ? '2026-01-15' : '2026-07-15',
        'closed_at': i <= 50 ? '2026-05-20T00:00:00Z' : null,
        'cycle_number': 3,
      },
  ],
});
List<PondBlock> reportsBlocks() => [
  PondBlock(
    id: 'north',
    name: 'North Block',
    pondIds: {for (var i = 1; i <= 50; i++) 'p$i'},
  ),
  PondBlock(
    id: 'south',
    name: 'South Block',
    pondIds: {for (var i = 51; i <= 100; i++) 'p$i'},
  ),
  const PondBlock(id: 'empty', name: 'Empty Block'),
];
Map<String, dynamic> reportsArchive(
  String id, {
  double transfer = 0,
  bool restricted = false,
  bool missing = false,
}) => {
  'cycle': {
    'id': id,
    'stocking_date': '2026-01-15',
    'closed_at': '2026-05-20T00:00:00Z',
    'total_feed_kg': 100 + transfer,
    'total_harvest_kg': 30,
  },
  'feeds': [
    {
      'inventory_product_id': 'inventory',
      'session_number': 1,
      'feed_date': '2026-02-01',
      'quantity_kg': 100,
      'display_name_snapshot': 'Grower feed',
      'cost_snapshot': restricted || missing ? null : 1000,
    },
  ],
  'harvests': [
    {
      'harvest_date': '2026-04-01',
      'count_per_kg': 100,
      'weight_kg': 10,
      'is_partial': true,
      'total_price': restricted || missing ? null : 2000,
    },
    {
      'harvest_date': '2026-05-01',
      'count_per_kg': 100,
      'weight_kg': 20,
      'is_partial': false,
      'total_price': restricted ? null : 4000,
    },
    {
      'harvest_date': '2026-05-01',
      'count_per_kg': 100,
      'weight_kg': 20,
      'total_price': restricted ? null : 4000,
      'revenue_excluded_from_estimate': true,
    },
  ],
  'expenses': restricted
      ? []
      : [
          {'expense_date': '2026-03-01', 'category': 'Labour', 'amount': 200},
        ],
  'financials': restricted
      ? null
      : {
          'seed_and_transport_rupees': 500,
          'other_manual_expenses_rupees': 200,
          'total_feed_kg': 100 + transfer,
          'total_feed_cost_rupees': (missing ? 0 : 1000) + transfer * 10,
          'application_expenses_rupees': 100,
          'realized_harvest_revenue_rupees': missing ? 4000 : 6000,
          'total_expenditure': (missing ? 800 : 1800) + transfer * 10,
          'costs_complete': !missing,
          'has_unpriced_harvests': missing,
          'feed_cost_transfer_rupees': transfer * 10,
        },
};
CycleReportResult reportsResult({int count = 3}) {
  final catalog = reportsCatalog(count: count);
  return CycleReportResult(
    farmId: 'farm',
    farmName: 'Blue Pond Farm',
    generatedAt: DateTime.utc(2026, 11, 15, 12),
    cycles: [
      for (final entry in catalog.cycles)
        ReportCycleResult(
          entry: entry,
          archive: PondCycleArchive.fromJson(
            reportsArchive(entry.id),
            entry.pond.id,
          ),
        ),
    ],
  );
}

CycleReportResult detailedReportsResult() {
  final catalog = reportsCatalog(count: 2);
  return CycleReportResult(
    farmId: 'farm',
    farmName: 'Blue Pond Farm',
    generatedAt: DateTime.utc(2026, 11, 18, 12),
    cycles: [
      for (var i = 0; i < catalog.cycles.length; i++)
        ReportCycleResult(
          entry: catalog.cycles[i],
          archive: PondCycleArchive.fromJson({
            'cycle': {
              'id': catalog.cycles[i].id,
              'stocking_date': '2026-01-01',
              'closed_at': '2026-06-01T00:00:00Z',
              'total_feed_kg': i == 0 ? 4500 : 3000,
              'total_harvest_kg': i == 0 ? 6000 : 3000,
              'total_seed': i == 0 ? 250000 : 150000,
            },
            'feeds': [
              for (var j = 0; j < 3; j++)
                {
                  'inventory_product_id': 'feed-$j',
                  'session_number': 1,
                  'feed_date': '2026-02-01',
                  'quantity_kg': (i == 0 ? 1000 : 500) + j * 500,
                  'display_name_snapshot': 'Feed ${['X', 'Y', 'Z'][j]}',
                  'cost_snapshot': ((i == 0 ? 1000 : 500) + j * 500) * 60,
                },
            ],
            'harvests': [
              if (i == 0) ...[
                {
                  'harvest_date': '2026-04-01',
                  'count_per_kg': 100,
                  'weight_kg': 1000,
                  'is_partial': true,
                  'total_price': 150000,
                },
                {
                  'harvest_date': '2026-05-01',
                  'count_per_kg': 60,
                  'weight_kg': 1000,
                  'is_partial': true,
                  'total_price': 200000,
                },
              ],
              {
                'harvest_date': '2026-06-01',
                'count_per_kg': 40,
                'weight_kg': i == 0 ? 4000 : 3000,
                'is_partial': false,
                'total_price': i == 0 ? 500000 : 400000,
              },
            ],
            'financials': {
              'seed_and_transport_rupees': i == 0 ? 50000 : 25000,
              'other_manual_expenses_rupees': i == 0 ? 50000 : 25000,
              'total_feed_kg': i == 0 ? 4500 : 3000,
              'total_feed_cost_rupees': i == 0 ? 270000 : 180000,
              'application_expenses_rupees': i == 0 ? 30000 : 15000,
              'realized_harvest_revenue_rupees': i == 0 ? 850000 : 400000,
              'total_expenditure': i == 0 ? 400000 : 245000,
              'costs_complete': true,
              'has_unpriced_harvests': false,
            },
          }, catalog.cycles[i].pond.id),
        ),
    ],
  );
}

CycleReportResult incompleteReportsResult({
  bool restricted = false,
  bool onlyMissing = false,
}) {
  final catalog = reportsCatalog(count: onlyMissing ? 1 : 2);
  return CycleReportResult(
    farmId: 'farm',
    farmName: 'Blue Pond Farm',
    generatedAt: DateTime.utc(2026, 11, 18, 12),
    cycles: [
      for (var i = 0; i < catalog.cycles.length; i++)
        ReportCycleResult(
          entry: catalog.cycles[i],
          archive: PondCycleArchive.fromJson(
            i == 0 && !onlyMissing
                ? reportsArchive(catalog.cycles[i].id)
                : reportsArchive(
                    catalog.cycles[i].id,
                    restricted: restricted,
                    missing: !restricted,
                  ),
            catalog.cycles[i].pond.id,
          ),
        ),
    ],
  );
}

/// Matches the amounts and proportions in the approved Single statement comp.
CycleReportResult statementReportsResult({
  bool loss = false,
  bool running = false,
}) {
  final catalog = reportsCatalog(count: 3);
  return CycleReportResult(
    farmId: 'farm',
    farmName: 'Blue Pond Farm',
    generatedAt: DateTime.utc(2026, 11, 18, 12),
    cycles: [
      for (final entry in catalog.cycles)
        ReportCycleResult(
          entry: entry,
          archive: PondCycleArchive.fromJson({
            'cycle': {
              'id': entry.id,
              'stocking_date': '2026-01-15',
              'closed_at': running ? null : '2026-05-20T00:00:00Z',
              'total_feed_kg': 3600,
              'total_harvest_kg': 2400,
            },
            'feeds': [
              {
                'feed_date': '2026-02-01',
                'quantity_kg': 3600,
                'session_number': 1,
                'inventory_product_id': 'feed-x',
                'display_name_snapshot': 'Feed X',
                'cost_snapshot': 268200,
              },
            ],
            'harvests': [
              {
                'harvest_date': '2026-05-20',
                'weight_kg': 2400,
                'count_per_kg': 40,
                'is_partial': running,
                'total_price': loss ? 400000 : 950000,
              },
            ],
            'financials': {
              'seed_and_transport_rupees': 89400,
              'other_manual_expenses_rupees': 298000 / 3,
              'total_feed_kg': 3600,
              'total_feed_cost_rupees': 268200,
              'application_expenses_rupees': 119200 / 3,
              'realized_harvest_revenue_rupees': loss ? 400000 : 950000,
              'total_expenditure': 1490000 / 3,
              'costs_complete': true,
              'has_unpriced_harvests': false,
            },
          }, entry.pond.id),
        ),
    ],
  );
}
