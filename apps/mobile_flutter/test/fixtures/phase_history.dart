import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';

PondCycleArchive phaseHistoryArchive({
  bool money = true,
  bool running = false,
}) => PondCycleArchive.fromJson({
  'cycle': {
    'id': 'old-crop',
    'pond_id': 'pond-a',
    'cycle_number': 1,
    'stocking_date': '2026-12-03',
    'culture_origin_date': '2026-11-20',
    if (!running) 'closed_at': '2026-12-05',
  },
  'applications': [
    for (final (id, day, name) in [
      ('prep', '2026-12-02', 'Preparation lime'),
      ('stock', '2026-12-03', 'Stocking-day mineral'),
      ('during', '2026-12-04', 'Cycle probiotic'),
    ])
      {
        'id': id,
        'treatment_date': day,
        'display_name_snapshot': name,
        'category_snapshot': 'Minerals',
        'quantity': 2,
        'unit': 'kg',
        if (money) 'amount': 100,
      },
  ],
  'water_reports': [
    for (final day in ['2026-12-02', '2026-12-03'])
      {'report_date': day, 'ph': 7.8, 'salinity': 12},
  ],
  'microbiology_reports': [
    for (final day in ['2026-12-02', '2026-12-03'])
      {
        'report_date': day,
        'yellow_colonies': 10,
        'green_colonies': 5,
        'total_vibrio_count': 15,
      },
  ],
  'expenses': [
    if (money)
      for (final (day, description, amount) in [
        ('2026-12-02', 'Preparation labour', 200),
        ('2026-12-03', 'Cycle labour', 400),
      ])
        {
          'expense_date': day,
          'category': 'OTHER',
          'daily_input_type': 'Labour',
          'description': description,
          'amount': amount,
        },
  ],
  'financials': money
      ? {
          'seed_and_transport_rupees': 0,
          'other_manual_expenses_rupees': 600,
          'total_feed_kg': 0,
          'total_feed_cost_rupees': 0,
          'application_expenses_rupees': 300,
          'realized_harvest_revenue_rupees': 0,
        }
      : null,
}, 'pond-a');
