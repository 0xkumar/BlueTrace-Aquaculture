import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> quantities() => {
    'purchased_pl': 1000,
    'bonus_pl': 100,
    'total_pl': 1100,
  };

  test('legacy and restricted responses keep their value unavailable', () {
    for (final data in [
      quantities(),
      {...quantities(), 'remaining_cost': null},
    ]) {
      final balance = StorePlBalance.fromJson(data);
      expect(balance.totalPl, 1100);
      expect(balance.hasRemainingCost, isFalse);
      // Existing allocation callers retain the decimal-string API.
      expect(balance.remainingCost, '0.00');
    }
  });

  test('a recorded zero value is available even when PL remain', () {
    for (final value in ['0', '0.00', 0]) {
      final balance = StorePlBalance.fromJson({
        ...quantities(),
        'remaining_cost': value,
      });
      expect(balance.hasRemainingCost, isTrue);
      expect(balance.remainingCost, '0.00');
      expect(balance.totalPl, 1100);
    }
  });

  test('owner response retains exact carrying value beyond JSON precision', () {
    final balance = StorePlBalance.fromJson({
      ...quantities(),
      'remaining_cost': '9007199254740993.21',
    });
    expect(balance.hasRemainingCost, isTrue);
    expect(balance.remainingCost, '9007199254740993.21');
  });

  test('malformed values fail instead of displaying a false zero cost', () {
    for (final value in ['-1.00', 'NaN', '1.001', '', '₹100']) {
      expect(
        () =>
            StorePlBalance.fromJson({...quantities(), 'remaining_cost': value}),
        throwsFormatException,
      );
    }
  });

  test('locally calculated and empty balances have known values', () {
    expect(const StorePlBalance.empty().hasRemainingCost, isTrue);
    expect(
      const StorePlBalance(
        purchasedPl: 1,
        bonusPl: 0,
        remainingCost: '2.35',
      ).hasRemainingCost,
      isTrue,
    );
    expect(
      const StorePlBalance(
        purchasedPl: 1,
        bonusPl: 0,
        hasRemainingCost: false,
      ).hasRemainingCost,
      isFalse,
    );
  });
}
