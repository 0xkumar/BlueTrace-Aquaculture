import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/buyer_join_repository.dart';
import 'package:aqualedger_mobile/core/data/harvest_desk_repository.dart';
import 'package:aqualedger_mobile/core/domain/mobile_number.dart';
import 'package:aqualedger_mobile/features/auth/auth_screens.dart';
import 'package:aqualedger_mobile/features/buyer/harvest_opportunities_screen.dart';
import 'package:aqualedger_mobile/features/farmer/harvest_contact.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> apply({String mobile = '9912744675'}) =>
    BuyerJoinRepository(demo: true).submit(
      buyerName: 'Test Seafood',
      contactPerson: 'Kumar',
      mobile: mobile,
      location: 'Nellore',
      fullAddress: '',
      registrationNumber: '',
      vannamei: true,
      tiger: false,
      notes: '',
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('phone normalization rejects letters and malformed numbers', () {
    expect(normalizeMobile('9912744675'), '+919912744675');
    expect(normalizeMobile('+91 99127 44675'), '+919912744675');
    for (final invalid in [
      'plain text',
      'abcdefghijk',
      '+91 1234567890',
      '99127abc4675',
      '+91 991274467',
      '+0000000000',
      '123',
      '',
    ]) {
      expect(
        () => normalizeMobile(invalid),
        throwsFormatException,
        reason: invalid,
      );
    }
  });
  test('invalid phone cannot create a buyer application', () async {
    await expectLater(apply(mobile: 'buyer phone text'), throwsFormatException);
    expect(await BuyerJoinRepository(demo: true).current(), isNull);
  });
  test(
    'buyer stays pending, rejected buyer can resubmit, approval unlocks quotes',
    () async {
      final buyer = BuyerJoinRepository(demo: true),
          desk = HarvestDeskRepository(demo: true);
      await expectLater(desk.invitations(), throwsFormatException);
      await apply();
      expect((await buyer.current())!.status, 'PENDING');
      await expectLater(desk.invitations(), throwsFormatException);
      await buyer.demoReview(false, note: 'Check address');
      expect((await buyer.current())!.reviewNote, 'Check address');
      await apply();
      expect((await buyer.current())!.status, 'PENDING');
      await buyer.demoReview(true);
      expect(await desk.invitations(), hasLength(2));
      await desk.send('demo-invite', 'Spot payment', 320);
      expect((await desk.messages('demo-invite')).single['price_per_kg'], 320);
      await expectLater(
        desk.send('demo-closed', 'Late quote', 400),
        throwsFormatException,
      );
      await expectLater(
        desk.send('demo-invite', 'Invalid price', double.nan),
        throwsFormatException,
      );
    },
  );
  testWidgets('buyer onboarding rejects plain text mobile in the UI', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const BuyerOnboardingScreen(),
        ),
      ),
    );
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Test Seafood');
    await tester.enterText(fields.at(1), 'Kumar');
    await tester.enterText(fields.at(2), 'not a phone');
    await tester.enterText(fields.at(3), 'Nellore');
    await tester.scrollUntilVisible(
      find.text('Submit for admin review'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Submit for admin review'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a valid mobile number'), findsOneWidget);
    expect(await BuyerJoinRepository(demo: true).current(), isNull);
  });
  for (final size in [const Size(360, 640), const Size(390, 844)]) {
    testWidgets('harvest support stays usable at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const HarvestContactScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('We buy your shrimp.'), findsOneWidget);
      expect(
        find.text('Best Price & Farmer Satisfaction is our Priority'),
        findsOneWidget,
      );
      expect(
        find.text('Connecting Shrimp farmers with Genuine Buyers.'),
        findsNothing,
      );
      for (final benefit in [
        'Farmer First Approach',
        'Best Market Price',
        'Fair & Transparent Grading',
        'Spot Payment',
      ]) {
        expect(find.text(benefit), findsOneWidget);
      }
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName ==
                  'assets/images/harvest-support-hero.webp',
        ),
        findsOneWidget,
      );
      expect(find.text('Call Buyer').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('Market Prices'));
      await tester.pumpAndSettle();
      expect(find.text('Market Prices').hitTestable(), findsOneWidget);
      expect(find.text('Call Buyer').hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Call Buyer')).dy,
        greaterThan(tester.getTopLeft(find.text('Market Prices')).dy),
      );
      expect(find.text('Request deal'), findsNothing);
      expect(find.text('Price/kg'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'approved buyer sees private chat and anonymous completion on small phone',
    (tester) async {
      await apply();
      await BuyerJoinRepository(demo: true).demoReview(true);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const BuyerOpportunitiesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      await tester.tap(find.text('Demo Coastal Farm · North pond'));
      await tester.pumpAndSettle();
      expect(find.text('Private conversation with BlueTrace'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
