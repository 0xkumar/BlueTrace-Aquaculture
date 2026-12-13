import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/domain/pond_initial_costs.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('rupee amounts accept optional values and reject invalid precision', () {
    expect(parsePondRupees(''), isNull);
    expect(parsePondRupees('15000.50'), 15000.50);
    for (final value in ['-1', '12.345', 'abc', 'Infinity']) {
      expect(() => parsePondRupees(value), throwsFormatException);
    }
  });

  test('demo pond retains both initial cost amounts', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = QuickInputRepository(demo: true);
    await repo.createPond(
      id: 'pond-with-costs',
      farmId: 'demo-farm',
      name: 'Cost Pond',
      species: Species.vannamei,
      totalSeed: 12000,
      date: DateTime.now(),
      trays: 4,
      hatchery: 'Named Hatchery',
      boundary: PondBoundary(const [
        LatLng(16, 81),
        LatLng(16, 81.001),
        LatLng(16.001, 81.001),
        LatLng(16.001, 81),
      ]),
      totalPlPriceRupees: 15000.50,
      transportationOtherExpensesRupees: 750.25,
    );
    final pond = (await repo.ponds()).single;
    expect(pond.data['total_pl_price_rupees'], 15000.50);
    expect(pond.data['transportation_other_expenses_rupees'], 750.25);
  });
}
