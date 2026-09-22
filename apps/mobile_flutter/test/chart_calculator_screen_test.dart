import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> open(WidgetTester tester, [String suffix = '']) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  appRouter.go('/farmer/calculator$suffix');
  await tester.pumpWidget(const ProviderScope(child: AquaLedgerApp()));
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Finder target) async {
  final scroll = find.byType(Scrollable).first;
  tester.state<ScrollableState>(scroll).position.jumpTo(0);
  await tester.pumpAndSettle();
  for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
    await tester.drag(scroll, const Offset(0, -200));
    await tester.pumpAndSettle();
  }
  await Scrollable.ensureVisible(tester.element(target.first), alignment: .5);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await reveal(tester, target);
  await tester.tap(target.first);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String field, String value) async {
  final target = find.byKey(ValueKey('calculator-$field'));
  await reveal(tester, target);
  await tester.enterText(target, value);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('menu opens a separate two-field Vannamei feed page by default', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(TextField), findsNothing);
    for (final title in [
      'Daily feed',
      'Estimated survival',
      'Estimated biomass',
      'Stocking density',
    ]) {
      await reveal(tester, find.text(title));
      expect(find.text(title), findsOneWidget);
    }
    await tapText(tester, 'Daily feed');
    expect(appRouter.state.uri.path, '/farmer/calculator/feed');
    expect(appRouter.state.uri.queryParameters['species'], 'vannamei');
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('ex: 55'), findsOneWidget);
    expect(find.text('ex: 125000'), findsOneWidget);
    await enter(tester, 'count', '50');
    await enter(tester, 'population', '100000');
    await tapText(tester, 'Calculate');
    expect(
      find.text('54.00 kg of feed required daily, based on this chart.'),
      findsOneWidget,
    );
    await enter(tester, 'count', '10');
    expect(find.text('Your result'), findsNothing);
    await tapText(tester, 'Calculate');
    expect(find.textContaining('chart covers 3–50 g'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.path, '/farmer/calculator');
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tiger choice survives back and chart opens separately', (
    tester,
  ) async {
    await open(tester);
    await tapText(tester, 'Monodon\n(Tiger shrimp)');
    await tapText(tester, 'Daily feed');
    await enter(tester, 'count', '50');
    await enter(tester, 'population', '100000');
    await tapText(tester, 'Calculate');
    expect(
      find.text('58.00 kg of feed required daily, based on this chart.'),
      findsOneWidget,
    );
    await tapText(tester, 'View feeding chart');
    expect(find.byType(DataTable), findsOneWidget);
    await tester.tap(find.byTooltip('Close chart'));
    await tester.pumpAndSettle();
    expect(find.byType(DataTable), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, 'Estimated biomass');
    expect(appRouter.state.uri.queryParameters['species'], 'tiger');
    expect(tester.takeException(), isNull);
  });

  testWidgets('survival has optional percentage and biomass has its own page', (
    tester,
  ) async {
    await open(tester, '/survival');
    expect(find.byType(TextField), findsNWidgets(2));
    await enter(tester, 'count', '50');
    await enter(tester, 'feed', '54');
    await tapText(tester, 'Also calculate survival %');
    await enter(tester, 'stocked', '80000');
    await tapText(tester, 'Calculate');
    expect(
      find.textContaining('1,00,000 shrimp are surviving'),
      findsOneWidget,
    );
    await tapText(tester, 'How this was calculated');
    expect(find.textContaining('125.00%'), findsOneWidget);
    await reveal(tester, find.textContaining('exceeds the PL stocked'));
    expect(find.textContaining('exceeds the PL stocked'), findsOneWidget);
    await open(tester, '/biomass');
    await enter(tester, 'count', '50');
    await enter(tester, 'feed', '54');
    await tapText(tester, 'Calculate');
    expect(
      find.text(
        'Estimated shrimp biomass is 2,000.00 kg, based on daily feed.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('density uses species units and deep-link back preserves Tiger', (
    tester,
  ) async {
    await open(tester, '/density');
    await enter(tester, 'area', '1');
    await enter(tester, 'population', '100000');
    await tapText(tester, 'Calculate');
    expect(
      find.textContaining('valid positive number for average water depth'),
      findsOneWidget,
    );
    await enter(tester, 'depth', '2');
    await tapText(tester, 'Calculate');
    expect(find.text('Stocking density is 12.36 shrimp/m³.'), findsOneWidget);
    await tapText(tester, 'Feet');
    await enter(tester, 'depth', '5');
    await tapText(tester, 'Calculate');
    expect(find.text('Stocking density is 16.21 shrimp/m³.'), findsOneWidget);
    await open(tester, '/density?species=tiger');
    expect(find.byKey(const ValueKey('calculator-depth')), findsNothing);
    await enter(tester, 'area', '1');
    await enter(tester, 'population', '100000');
    await tapText(tester, 'Calculate');
    expect(find.text('Stocking density is 24.71 shrimp/m².'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.toString(), '/farmer/calculator?species=tiger');
    expect(tester.takeException(), isNull);
  });
}
