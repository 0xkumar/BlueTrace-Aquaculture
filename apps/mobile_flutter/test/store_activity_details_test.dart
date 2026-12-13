import 'package:aqualedger_mobile/core/domain/store_activity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final before = <String, dynamic>{
    'name': 'Avanthi Bact',
    'category': 'Probiotics',
    'quantity': 10,
    'unit': 'kg',
    'total_cost': 1200,
    'record_date': '2026-11-27',
  };
  StoreActivity event({
    Map<String, dynamic>? b,
    Map<String, dynamic>? a,
    String type = 'purchase_edited',
  }) => StoreActivity.fromJson(
    demoStoreActivity(
      key: 'edit',
      farm: 'farm',
      type: type,
      actor: 'Rajesh',
      before: b,
      after: a,
    ),
  );
  test(
    'comparison identifies only fields actually changed and preserves original saved values',
    () {
      final after = {...before, 'quantity': 8};
      final e = event(b: before, a: after);
      after['quantity'] = 6;
      expect(e.changes, ['Quantity: 10 kg to 8 kg']);
      expect(e.beforeFields['Total'], '₹1,200.00');
      expect(e.afterFields['Quantity'], '8 kg');
      expect(e.product, 'Avanthi Bact');
      expect(e.shortLabel, 'Edit');
    },
  );
  test('pack, name and category corrections appear in the comparison', () {
    final b = {...before, 'package_weight': 1, 'package_unit': 'bottles'};
    final a = {
      ...b,
      'name': 'Correct name',
      'category': 'Other',
      'package_weight': 2,
      'package_unit': 'buckets',
    };
    expect(event(b: b, a: a).changes, [
      'Product: Avanthi Bact to Correct name',
      'Category: Probiotics to Other',
      'Pack: bottles / 1 kg to buckets / 2 kg',
    ]);
  });
  test(
    'missing historical images do not invent a before or after purchase',
    () {
      final old = event();
      expect(old.beforeFields, isEmpty);
      expect(old.afterFields, isEmpty);
      expect(old.changes, isEmpty);
      expect(old.product, 'Product not recorded');
      expect(event(b: before, type: 'purchase_deleted').after, isNull);
      expect(event(b: before, type: 'purchase_deleted').shortLabel, 'Delete');
    },
  );
  test(
    'display preserves liquid units, fractional quantities and private-price absence',
    () {
      final fields = activityFields({
        'quantity': 1.125,
        'unit': 'L',
        'record_date': '2026-11-27',
      });
      expect(fields['Quantity'], '1.125 L');
      expect(fields['Date'], '27 Nov 2026');
      expect(fields.containsKey('Total'), isFalse);
    },
  );
  test(
    'PL unit prices keep six decimal places and remain part of the comparison',
    () {
      final b = {'name': 'PL', 'each_price': '0.123456'};
      final a = {'name': 'PL', 'each_price': '0.234567'};
      expect(event(b: b, a: a).changes, ['Price / PL: ₹0.123456 to ₹0.234567']);
    },
  );
}
