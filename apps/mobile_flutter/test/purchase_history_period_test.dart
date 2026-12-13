import 'package:aqualedger_mobile/core/domain/purchase_history_period.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('purchase periods have the requested order and labels', () {
    expect(PurchaseHistoryPeriod.values.map((period) => period.label), [
      'All',
      '1 Month',
      '3 Months',
      '6 Months',
      'Custom Date',
    ]);
  });

  test('calendar month cutoffs clamp short months and cross years', () {
    expect(
      PurchaseHistoryPeriod.oneMonth.startDate(DateTime(2028, 3, 31)),
      DateTime(2028, 2, 29),
    );
    expect(
      PurchaseHistoryPeriod.oneMonth.startDate(DateTime(2027, 1, 31)),
      DateTime(2026, 12, 31),
    );
    expect(
      PurchaseHistoryPeriod.threeMonths.startDate(DateTime(2026, 5, 31)),
      DateTime(2026, 2, 28),
    );
    expect(
      PurchaseHistoryPeriod.sixMonths.startDate(DateTime(2026, 8, 31)),
      DateTime(2026, 2, 28),
    );
  });

  test('All has no cutoff and custom dates use the whole selected day', () {
    final today = DateTime(2026, 11, 1, 19);
    expect(
      PurchaseHistoryPeriod.all.startDate(
        today,
        customDate: DateTime(2026, 10, 1),
      ),
      isNull,
    );
    expect(
      PurchaseHistoryPeriod.customDate.startDate(
        today,
        customDate: DateTime(2026, 10, 2, 17, 30),
      ),
      DateTime(2026, 10, 2),
    );
  });
}
