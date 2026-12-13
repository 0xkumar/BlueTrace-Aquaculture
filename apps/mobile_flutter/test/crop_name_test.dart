import 'package:aqualedger_mobile/core/domain/crop_name.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('seasonal presets are never offered in any calendar year or season', () {
    for (final date in [
      DateTime(2026, 1, 1),
      DateTime(2026, 2, 28),
      DateTime(2026, 3, 1),
      DateTime(2026, 7, 1),
      DateTime(2026, 12, 31),
      DateTime(2027, 1, 1),
      DateTime(2028, 2, 29),
    ]) {
      expect(CropName.defaultsFor(date), isEmpty, reason: '$date');
    }
  });

  test('India calendar boundaries never restore retired seasonal presets', () {
    for (final instant in [
      DateTime.utc(2026, 12, 31, 18, 29, 59),
      DateTime.utc(2026, 12, 31, 18, 30),
      DateTime.utc(2027, 2, 28, 18, 30),
    ]) {
      expect(CropName.defaultsFor(storePlToday(now: instant)), isEmpty);
    }
  });

  test('retired exact labels remain recognizable for cache cleanup', () {
    expect(CropName.standardYear(' winter   crop 2026 '), 2026);
    expect(CropName.standardYear('Summer Crop 2025'), 2025);
    expect(CropName.standardYear('Rainy Crop 2027'), 2027);
    expect(CropName.standardYear('Winter Crop 2026 Farm A'), isNull);
    expect(CropName.standardYear('My Summer Crop'), isNull);
  });
}
