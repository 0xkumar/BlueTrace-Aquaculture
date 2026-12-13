import '../models/models.dart';

/// Adapts authorized pending-preparation records to the native history views.
/// There is no crop start or DOC until PL are actually stocked.
PondHistory preparationRecordHistory(Map<String, dynamic> data) {
  List<Map<String, dynamic>> rows(String section) => [
    for (final row in data[section] as List? ?? const [])
      Map<String, dynamic>.from(row as Map),
  ];
  double? number(dynamic value) =>
      value is num ? value.toDouble() : double.tryParse('$value');
  DateTime date(Map<String, dynamic> row, String key) =>
      DateTime.parse(row[key] as String);
  final financials = data['can_view_financials'] == true;
  final expenses = financials
      ? [
          for (final row in rows('expenses'))
            if (number(row['amount']) case final double amount)
              PondExpenseHistoryEntry(
                date: date(row, 'expense_date'),
                category: row['category'] as String? ?? 'OTHER',
                dailyInputType: row['daily_input_type'] as String? ?? 'Other',
                description: row['description'] as String?,
                amountRupees: amount,
              ),
        ]
      : <PondExpenseHistoryEntry>[];
  final applications = [
    for (final row in rows('applications'))
      PondApplicationHistoryEntry(
        id: row['id'] as String?,
        date: date(row, 'treatment_date'),
        name:
            row['display_name_snapshot'] as String? ??
            row['display_name'] as String? ??
            'Treatment product',
        quantity: number(row['quantity']),
        unit: row['unit'] as String? ?? '',
        amount: financials ? number(row['amount']) : null,
        productType: row['product_type'] as String?,
        category:
            row['category_snapshot'] as String? ?? row['category'] as String?,
        notes: row['notes'] as String?,
      ),
  ];
  return PondHistory(
    feedEntries: const [],
    counts: const [],
    applications: applications,
    waterReports: [
      for (final row in rows('water_reports'))
        PondWaterHistoryEntry(
          date: date(row, 'report_date'),
          measurements: {
            for (final entry in row.entries)
              if (_waterMeasurements.contains(entry.key) &&
                  number(entry.value) != null)
                entry.key: number(entry.value)!,
          },
          notes: row['notes'] as String? ?? '',
          shrimpDistress: row['shrimp_distress'] as bool?,
          ammoniaBasis: row['ammonia_basis'] as String?,
          nitriteBasis: row['nitrite_basis'] as String?,
        ),
    ],
    vibrioReports: [
      for (final row in rows('microbiology_reports'))
        PondVibrioHistoryEntry(
          date: date(row, 'report_date'),
          yellowColonies: number(row['yellow_colonies']) ?? 0,
          greenColonies: number(row['green_colonies']) ?? 0,
          totalVibrioCount:
              number(row['total_vibrio_count']) ??
              (number(row['yellow_colonies']) ?? 0) +
                  (number(row['green_colonies']) ?? 0),
          totalBacteriaCount: number(row['total_bacteria_count']),
          notes: row['notes'] as String? ?? '',
        ),
    ],
    financials: financials
        ? PondFinancialHistory(
            seedAndTransportRupees: 0,
            totalFeedKg: 0,
            totalFeedCostRupees: 0,
            realizedHarvestRevenueRupees: 0,
            countPrices: const {},
            applicationExpensesRupees: applications.fold(
              0,
              (sum, e) => sum + (e.amount ?? 0),
            ),
            otherManualExpensesRupees: expenses.fold(
              0,
              (sum, e) => sum + e.amountRupees,
            ),
            expenses: expenses,
          )
        : null,
  );
}

const _waterMeasurements = {
  'ph',
  'ph_morning',
  'ph_evening',
  'dissolved_oxygen',
  'salinity',
  'temperature',
  'total_alkalinity',
  'carbonates',
  'bicarbonates',
  'calcium',
  'magnesium',
  'total_hardness',
  'potassium',
  'sodium',
  'chloride',
  'total_ammonia',
  'ionised_ammonia',
  'un_ionised_ammonia',
  'nitrites',
  'nitrates',
  'total_green_colonies',
  'total_yellow_colonies',
  'pond_area_acres',
  'water_depth_feet',
};
