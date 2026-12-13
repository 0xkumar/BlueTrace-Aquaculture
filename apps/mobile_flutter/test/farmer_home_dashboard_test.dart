import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/today_prices_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('today prices use the India date across UTC midnight', () {
    expect(
      referencePriceDay(DateTime.parse('2026-09-26T18:29:00Z')),
      '2026-09-26',
    );
    expect(
      referencePriceDay(DateTime.parse('2026-09-26T18:31:00Z')),
      '2026-09-27',
    );
  });

  testWidgets(
    'today prices shows published Vannamei rates without species switching',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            todayReferencePricesProvider.overrideWith(
              (ref) async => const [
                ReferencePrice(
                  species: Species.vannamei,
                  count: 50,
                  pricePerKg: 300,
                  market: 'India',
                ),
                ReferencePrice(
                  species: Species.tiger,
                  count: 30,
                  pricePerKg: 500,
                  market: 'Test market B',
                ),
              ],
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const TodayPricesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('₹300'), findsOneWidget);
      expect(find.text('₹500'), findsNothing);
      expect(find.text('All'), findsNothing);
      expect(find.text('Vannamei'), findsOneWidget);
      expect(find.byKey(const ValueKey('price-species-tiger')), findsNothing);
      expect(find.text('Test market B'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
