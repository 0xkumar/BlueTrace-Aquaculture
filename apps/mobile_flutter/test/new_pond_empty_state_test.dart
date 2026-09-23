import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _newPond = PondSummary(
  id: 'new-pond',
  name: 'New Pond',
  species: Species.tiger,
  doc: 1,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.countNotDue,
);

const _unstockedPond = PondSummary(
  id: 'unstocked-pond',
  name: 'Pond C',
  species: Species.vannamei,
  doc: 0,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.unstocked,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('new pond hides count status and Pond insights', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [_newPond]),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const PondDetailScreen(pondId: 'new-pond'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Count not due'), findsNothing);
    expect(find.text('Estimated biomass'), findsNothing);
    expect(find.text('Pond insights'), findsNothing);
    expect(find.text('— kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unstocked home card only offers Stock pond', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [_unstockedPond]),
          farmerIdentityProvider.overrideWith(
            (ref) async => const FarmerIdentity(
              name: 'Test Farmer',
              farmName: 'Test Farm',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerHomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Stock pond'),
      250,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Stock pond'), findsOneWidget);
    expect(find.text('Open pond'), findsNothing);
    expect(find.text('+ Add feed'), findsNothing);
    expect(find.text('Update records'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('farmer home promotions swipe from harvest to seed guarantee', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => const []),
          farmerIdentityProvider.overrideWith(
            (ref) async => const FarmerIdentity(
              name: 'Test Farmer',
              farmName: 'Test Farm',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const FarmerHomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Best Harvest\nPrice').hitTestable(), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-360, 0));
    await tester.pumpAndSettle();

    expect(find.text('40-Day Seed\nGuarantee').hitTestable(), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/images/seed-guarantee-banner.png',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('unstocked pond cannot open daily feed or applications', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pondsProvider.overrideWith((ref) async => [_unstockedPond]),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const DailyRecordsScreen(pondId: 'unstocked-pond'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stock this pond first'), findsOneWidget);
    expect(find.text('Stock pond'), findsOneWidget);
    expect(find.text('Feeding sessions'), findsNothing);
    expect(find.text('Pond applications'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('daily feed starts blank with a visible kg unit', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          pondsProvider.overrideWith((ref) async => [_newPond]),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const DailyRecordsScreen(pondId: 'new-pond'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final feedFields = tester
        .widgetList<TextField>(find.byType(TextField))
        .where((field) => field.decoration?.suffixText == 'kg');
    expect(feedFields, hasLength(4));
    expect(
      feedFields.every((field) => field.controller?.text.isEmpty ?? true),
      isTrue,
    );
    expect(
      feedFields.every((field) => field.decoration?.hintText == ''),
      isTrue,
    );
    expect(find.text('— kg'), findsOneWidget);
    expect(find.textContaining('Count not due'), findsNothing);
    expect(find.text('Count schedule'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved pond application stays visible in today records', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          pondsProvider.overrideWith((ref) async => [_newPond]),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const DailyRecordsScreen(pondId: 'new-pond'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Pond applications'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No pond applications added today'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Demo catalog only'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Quantity'), '2');
    await tester.enterText(
      find.widgetWithText(TextField, 'Total amount'),
      '450',
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Save application'));
    await tester.pumpAndSettle();

    expect(find.text('Probiotic'), findsOneWidget);
    expect(find.textContaining('2 kg'), findsOneWidget);
    expect(find.text('₹450'), findsOneWidget);
    expect(find.text('No pond applications added today'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'feed tick saves, total updates, and an extra feeding can be cancelled or removed',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appRepositoryProvider.overrideWithValue(DemoAppRepository()),
            pondsProvider.overrideWith((ref) async => [_newPond]),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const DailyRecordsScreen(pondId: 'new-pond'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final feedFields = find
          .byType(TextField)
          .evaluate()
          .where(
            (element) =>
                (element.widget as TextField).decoration?.suffixText == 'kg',
          )
          .toList();
      await tester.enterText(find.byWidget(feedFields.first.widget), '12.5');
      await tester.pump();
      expect(find.text('12.5 kg'), findsOneWidget);
      await tester.tap(find.byTooltip('Save Feed 1'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Feed saved'), findsOneWidget);
      await tester.tap(find.text('Add another feeding'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Feed 5'), findsOneWidget);
      final remove = find.byIcon(Icons.delete_outline);
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.text('Remove Feed 5?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Feed 5'), findsOneWidget);
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Feed 5'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
