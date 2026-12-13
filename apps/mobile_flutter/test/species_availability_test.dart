import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/buyer_join_repository.dart';
import 'package:aqualedger_mobile/core/data/hatchery_join_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/auth/auth_screens.dart';
import 'package:aqualedger_mobile/features/buyer/buyer_screens.dart';
import 'package:aqualedger_mobile/features/hatchery/hatchery_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('new Tiger cycles and prices are rejected before saving', () async {
    final repo = DemoAppRepository();
    await expectLater(
      repo.publishBuyerPrices(species: Species.tiger, prices: {40: 500}),
      throwsFormatException,
    );
    await expectLater(
      repo.setHatcheryAvailability(species: Species.tiger, available: true),
      throwsFormatException,
    );
    await expectLater(
      QuickInputRepository(demo: true).createCycle(
        const QuickPond({'id': 'p', 'farm_id': 'farm'}),
        requestId: 'new-cycle',
        totalSeed: 10000,
        stockingDate: DateTime.now(),
        batchMonth: DateTime.now(),
        trays: 4,
        hatchery: 'Test hatchery',
        species: Species.tiger,
      ),
      throwsFormatException,
    );
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test('buyer and hatchery applications cannot enable Tiger', () async {
    await expectLater(
      BuyerJoinRepository(demo: true).submit(
        buyerName: 'Buyer',
        contactPerson: 'Ravi',
        mobile: '9876543210',
        location: 'Nellore',
        fullAddress: '',
        registrationNumber: '',
        vannamei: true,
        tiger: true,
        notes: '',
      ),
      throwsFormatException,
    );
    await expectLater(
      HatcheryJoinRepository(demo: true).submit(
        hatcheryName: 'Hatchery',
        contactPerson: 'Ravi',
        mobile: '9876543210',
        location: 'Nellore',
        fullAddress: '',
        registrationNumber: '',
        vannamei: true,
        tiger: true,
        notes: '',
      ),
      throwsFormatException,
    );
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  for (final (name, screen) in <(String, Widget)>[
    ('buyer signup', const BuyerOnboardingScreen()),
    ('hatchery signup', const HatcheryOnboardingScreen()),
    ('buyer prices', const BuyerPricesScreen()),
    ('hatchery availability', const HatcheryAvailabilityScreen()),
  ]) {
    testWidgets('$name only offers Vannamei', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: AquaTheme.light, home: screen),
        ),
      );
      await tester.pumpAndSettle();
      if (name.contains('signup')) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -1500));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Vannamei'), findsWidgets);
      expect(find.textContaining('Tiger'), findsNothing);
      expect(find.textContaining('Monodon'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
