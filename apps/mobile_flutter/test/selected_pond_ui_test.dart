import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_weight.dart';
import 'package:aqualedger_mobile/core/widgets/common.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/nursery_shifting_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_page_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'selected_pond_ui_test_support.dart';

Future<void> _scrollToEnd(WidgetTester tester) async {
  final state = tester.state<ScrollableState>(find.byType(Scrollable).first);
  state.position.jumpTo(state.position.maxScrollExtent);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async => seedSelectedPondUi());

  testWidgets('Profile name cancel leaves the saved account unchanged', (
    tester,
  ) async {
    await pumpSelectedPondPage(
      tester,
      screen: const FarmerProfileScreen(),
      path: '/farmer/profile',
    );
    await tester.tap(find.byTooltip('Edit your name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Changed name');
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    final identity = await DemoAppRepository().farmerIdentity();
    expect(identity.name, 'Ravi Kumar');
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('Changed name'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profile name save persists and refreshes the account card', (
    tester,
  ) async {
    await pumpSelectedPondPage(
      tester,
      screen: const FarmerProfileScreen(),
      path: '/farmer/profile',
    );
    await tester.tap(find.byTooltip('Edit your name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Sita Devi  ');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    final identity = await DemoAppRepository().farmerIdentity();
    expect(identity.name, 'Sita Devi');
    expect(find.text('Sita Devi'), findsOneWidget);
    expect(find.textContaining('Coastal Farm'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profile keeps the existing Team and permissions route', (
    tester,
  ) async {
    await pumpSelectedPondPage(
      tester,
      screen: const FarmerProfileScreen(),
      path: '/farmer/profile',
    );
    await tester.tap(find.text('Team & permissions'));
    await tester.pumpAndSettle();
    expect(find.text('Team route opened'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profile logout requires confirmation and keeps farm records', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getStringList(QuickInputRepository.pondsKey);
    await pumpSelectedPondPage(
      tester,
      screen: const FarmerProfileScreen(),
      path: '/farmer/profile',
    );
    await _scrollToEnd(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Log out of BlueTrace?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(FarmerProfileScreen), findsOneWidget);
    expect(find.text('Login route opened'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Login route opened'), findsOneWidget);
    expect(prefs.getStringList(QuickInputRepository.pondsKey), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Insights retains protocol values and the actual pond header', (
    tester,
  ) async {
    final repository = DemoAppRepository();
    final pond = (await repository.farmerPonds()).singleWhere(
      (pond) => pond.id == selectedSourcePond,
    );
    final metrics = await repository.pondInsights(selectedSourcePond);
    final weight = PondWeightReading.fromInsights(metrics, pond);
    await pumpSelectedPondPage(
      tester,
      screen: const PondInsightsScreen(pondId: selectedSourcePond),
      path: '/farmer/pond/$selectedSourcePond/insights',
    );
    expect(find.text('Nursery 1'), findsOneWidget);
    expect(find.textContaining('Coastal Farm'), findsOneWidget);
    expect(find.text('DOC 40'), findsOneWidget);
    expect(find.textContaining('Stocked '), findsAtLeastNWidgets(1));
    final cards = tester.widgetList<MetricCard>(find.byType(MetricCard));
    expect(
      cards.singleWhere((card) => card.label == 'Average shrimp weight').value,
      '${(1000 / weight.grams!).round()} Count',
    );
    expect(
      cards.singleWhere((card) => card.label == 'Total feed used').value,
      '${metrics.totalFeedKg!.toStringAsFixed(1)} kg',
    );
    expect(
      cards.singleWhere((card) => card.label == 'FCR').value,
      metrics.fcr!.toStringAsFixed(2),
    );
    expect(find.text('Based on density & DOC'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Closed crop insights offer no Update count write action', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      QuickInputRepository.pondsKey,
      prefs.getStringList(QuickInputRepository.pondsKey)!.map((encoded) {
        final row = jsonDecode(encoded) as Map<String, dynamic>;
        if (row['id'] == selectedSourcePond) {
          row['status'] = 'CLOSED';
          row['closed_at'] = DateTime.now().toIso8601String();
        }
        return jsonEncode(row);
      }).toList(),
    );
    await pumpSelectedPondPage(
      tester,
      screen: const PondInsightsScreen(pondId: selectedSourcePond),
      path: '/farmer/pond/$selectedSourcePond/insights',
    );
    expect(find.text('Cycle closed'), findsOneWidget);
    expect(find.byKey(const ValueKey('insights-update-count')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Insights keep missing financial amounts unavailable', (
    tester,
  ) async {
    await pumpSelectedPondPage(
      tester,
      screen: const PondInsightsScreen(pondId: selectedSourcePond),
      path: '/farmer/pond/$selectedSourcePond/insights',
      recordedFinancials: false,
    );
    await _scrollToEnd(tester);
    final rows = tester.widgetList<PondPageLine>(find.byType(PondPageLine));
    for (final label in [
      'Feed cost',
      'Applications',
      'PL, transport & other expenses',
      'Total costs',
      'Estimated stock value',
    ]) {
      expect(rows.singleWhere((row) => row.label == label).value, '—');
    }
    expect(tester.takeException(), isNull);
  });

  for (final page in ['insights', 'nursery', 'profile']) {
    testWidgets('$page fits 360px with larger text and long account names', (
      tester,
    ) async {
      await seedSelectedPondUi(longNames: true);
      final (screen, path) = switch (page) {
        'insights' => (
          const PondInsightsScreen(pondId: selectedSourcePond),
          '/farmer/pond/$selectedSourcePond/insights',
        ),
        'nursery' => (
          const NurseryShiftingScreen(pondId: selectedSourcePond),
          '/farmer/pond/$selectedSourcePond/nursery-shifting',
        ),
        _ => (const FarmerProfileScreen(), '/farmer/profile'),
      };
      await pumpSelectedPondPage(
        tester,
        screen: screen,
        path: path,
        width: 360,
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
      if (page == 'nursery') {
        expect(find.byKey(const ValueKey('shift-create-new')), findsNothing);
        expect(
          find.byKey(const ValueKey('shift-existing-pond')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await _scrollToEnd(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Nursery review fits 360px with larger text before confirmation',
    (tester) async {
      await pumpSelectedPondPage(
        tester,
        screen: const NurseryShiftingScreen(pondId: selectedSourcePond),
        path: '/farmer/pond/$selectedSourcePond/nursery-shifting',
        width: 360,
        textScale: 1.5,
      );
      await selectExistingNurseryPond(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('review-nursery-shift')),
      );
      await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('confirm-nursery-shift')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await _scrollToEnd(tester);
      expect(tester.takeException(), isNull);
      final saved = await NurseryShiftingRepository(
        demo: true,
      ).history(selectedSourcePond);
      expect(saved, hasLength(1), reason: 'Review does not save the transfer.');
    },
  );
}
