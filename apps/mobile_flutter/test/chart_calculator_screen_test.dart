import 'package:aqualedger_mobile/app/app.dart';
import 'package:aqualedger_mobile/app/theme.dart';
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

Finder activeList(WidgetTester tester) {
  final menu = find.byKey(const ValueKey('calculator-menu'));
  if (menu.evaluate().isNotEmpty) return menu;
  for (final tool in [
    'feed',
    'blindFeed',
    'survival',
    'biomass',
    'density',
    'productAmount',
  ]) {
    final tab = find.byKey(ValueKey('calculator-tab-$tool'));
    if (tab.evaluate().isNotEmpty &&
        tester.widget<Semantics>(tab).properties.selected == true) {
      return find.byKey(ValueKey('calculator-scroll-$tool'));
    }
  }
  throw StateError('No active calculator list was found.');
}

Finder inActiveList(WidgetTester tester, Finder target) =>
    find.descendant(of: activeList(tester), matching: target);

Future<void> reveal(WidgetTester tester, Finder target) async {
  final list = activeList(tester);
  target = find.descendant(of: list, matching: target);
  final scroll = find
      .descendant(of: list, matching: find.byType(Scrollable))
      .first;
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
  await tester.tap(inActiveList(tester, target).first);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String field, String value) async {
  final target = find.byKey(ValueKey('calculator-$field'));
  await reveal(tester, target);
  await tester.enterText(inActiveList(tester, target), value);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('compact lagoon menu opens the default feed calculator', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Calculators'), findsOneWidget);
    expect(
      tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
      AquaColors.brand,
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).bottomNavigationBar,
      isNull,
    );
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('Vannamei'), findsNothing);
    expect(find.textContaining('Monodon'), findsNothing);
    final titles = [
      'Feed Calculator',
      'Blind Feed Calculator',
      'Survival Calculator',
      'Biomass Calculator',
      'Stocking Density Calculator',
      'Product Dosage Calculator',
    ];
    final tools = [
      'feed',
      'blindFeed',
      'survival',
      'biomass',
      'density',
      'productAmount',
    ];
    for (var i = 0; i < titles.length; i++) {
      expect(find.text(titles[i]), findsOneWidget);
      final option = find.byKey(ValueKey('calculator-tool-${tools[i]}'));
      expect(option.hitTestable(), findsOneWidget);
      expect(tester.getSize(option).height, greaterThanOrEqualTo(64));
      expect(tester.getTopLeft(option).dx, 16);
      if (i > 0) {
        final previous = find.byKey(
          ValueKey('calculator-tool-${tools[i - 1]}'),
        );
        expect(
          tester.getTopLeft(option).dy,
          greaterThan(tester.getBottomLeft(previous).dy),
        );
      }
    }
    final feedOption = find.byKey(const ValueKey('calculator-tool-feed'));
    expect(
      tester.getTopLeft(feedOption).dy -
          tester.getBottomLeft(find.byType(AppBar)).dy,
      lessThanOrEqualTo(24),
    );
    await tapText(tester, 'Feed Calculator');
    expect(appRouter.state.uri.path, '/farmer/calculator/feed');
    expect(appRouter.state.uri.queryParameters, isEmpty);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('ex: 55'), findsOneWidget);
    expect(find.text('ex: 125000'), findsOneWidget);
    await enter(tester, 'count', '50');
    await enter(tester, 'population', '100000');
    await tapText(tester, 'Calculate');
    expect(
      find.text(
        '54.00 kg of feed is required daily for 1,00,000 shrimp at 50 count.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('based on this chart'), findsNothing);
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

  testWidgets('calculator tabs support tapping and horizontal swiping', (
    tester,
  ) async {
    await open(tester, '/feed');

    expect(find.byKey(const ValueKey('calculator-tab-bar')), findsOneWidget);
    for (final tool in [
      'feed',
      'blindFeed',
      'survival',
      'biomass',
      'density',
      'productAmount',
    ]) {
      expect(find.byKey(ValueKey('calculator-tab-$tool')), findsOneWidget);
    }

    final feedTab = tester.widget<Semantics>(
      find.byKey(const ValueKey('calculator-tab-feed')),
    );
    expect(feedTab.properties.selected, isTrue);

    await tester.tap(find.byKey(const ValueKey('calculator-tab-survival')));
    await tester.pumpAndSettle();
    final survivalTab = tester.widget<Semantics>(
      find.byKey(const ValueKey('calculator-tab-survival')),
    );
    expect(survivalTab.properties.selected, isTrue);
    expect(find.text('Also calculate survival %'), findsOneWidget);

    await enter(tester, 'count', '47');
    await tester.dragFrom(
      tester.getTopLeft(
            find.byKey(const ValueKey('calculator-page-survival')),
          ) +
          const Offset(300, 24),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    final biomassTab = tester.widget<Semantics>(
      find.byKey(const ValueKey('calculator-tab-biomass')),
    );
    expect(biomassTab.properties.selected, isTrue);
    expect(find.text('Also calculate survival %'), findsNothing);

    await tester.dragFrom(
      tester.getTopLeft(find.byKey(const ValueKey('calculator-page-biomass'))) +
          const Offset(30, 24),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('calculator-count')))
          .controller!
          .text,
      '47',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('blind feed uses the supplied daily schedule including DOC 0', (
    tester,
  ) async {
    await open(tester, '/blindFeed');
    expect(find.text('Calculators'), findsOneWidget);
    expect(find.text('Total Shrimp / PL'), findsOneWidget);
    expect(find.text('Day of Culture (DOC)'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('View feeding chart'), findsNothing);
    await enter(tester, 'population', '100000');

    for (final sample in <int, String>{
      0: '2.000',
      23: '9.300',
      35: '16.000',
    }.entries) {
      await enter(tester, 'doc', '${sample.key}');
      expect(find.text('Your result'), findsNothing);
      await tapText(tester, 'Calculate');
      final result = find.text(
        '${sample.value} kg/day\nfor 1,00,000 shrimp · DOC ${sample.key}',
      );
      await reveal(tester, result);
      expect(result, findsOneWidget);
      expect(find.textContaining('outside 25,000'), findsNothing);
    }

    await tapText(tester, 'How this was calculated');
    expect(find.textContaining('4,000 g for 25,000 shrimp'), findsOneWidget);
    expect(find.textContaining('Week 5'), findsOneWidget);
    await enter(tester, 'population', '10000');
    expect(find.text('Your result'), findsNothing);
    await tapText(tester, 'Calculate');
    final scaled = find.text('1.600 kg/day\nfor 10,000 shrimp · DOC 35');
    await reveal(tester, scaled);
    expect(scaled, findsOneWidget);
    final warning = find.textContaining('outside 25,000–5,00,000');
    await reveal(tester, warning);
    expect(warning, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('blind feed rejects invalid shrimp quantities and culture days', (
    tester,
  ) async {
    await open(tester, '/blindFeed');
    await enter(tester, 'doc', '0');
    for (final sample in <String, String>{
      '': 'Total shrimp must be a valid number.',
      'invalid': 'Total shrimp must be a valid number.',
      '0': 'Total shrimp must be greater than 0.',
      '25000.5': 'Total shrimp must be a whole number.',
    }.entries) {
      await enter(tester, 'population', sample.key);
      await tapText(tester, 'Calculate');
      expect(find.text(sample.value), findsOneWidget);
      expect(find.text('Your result'), findsNothing);
    }
    await enter(tester, 'population', '25000');
    for (final sample in <String, String>{
      '': 'DOC must be a valid number.',
      '23.5': 'DOC must be a whole number.',
      '-1': 'Blind feeding calculator supports DOC 0 through DOC 35.',
      '36': 'Blind feeding calculator supports DOC 0 through DOC 35.',
    }.entries) {
      await enter(tester, 'doc', sample.key);
      await tapText(tester, 'Calculate');
      expect(find.text(sample.value), findsOneWidget);
      expect(find.text('Your result'), findsNothing);
    }
    await enter(tester, 'doc', '23');
    expect(find.textContaining('supports DOC 0 through DOC 35'), findsNothing);
    await tapText(tester, 'Calculate');
    final result = find.text('2.325 kg/day\nfor 25,000 shrimp · DOC 23');
    await reveal(tester, result);
    expect(result, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('blind feed swipe preserves independent inputs and its result', (
    tester,
  ) async {
    await open(tester, '/feed');
    await enter(tester, 'count', '50');
    await enter(tester, 'population', '100000');

    Future<void> swipe(String tool, bool forward) async {
      final page = find.byKey(ValueKey('calculator-page-$tool'));
      await tester.dragFrom(
        tester.getTopLeft(page) + Offset(forward ? 300 : 30, 24),
        Offset(forward ? -300 : 300, 0),
      );
      await tester.pumpAndSettle();
    }

    await swipe('feed', true);
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('calculator-tab-blindFeed')),
          )
          .properties
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<TextField>(
            inActiveList(
              tester,
              find.byKey(const ValueKey('calculator-population')),
            ),
          )
          .controller!
          .text,
      isEmpty,
    );
    await enter(tester, 'population', '25000');
    await enter(tester, 'doc', '23');
    await tapText(tester, 'Calculate');
    await swipe('blindFeed', true);
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('calculator-tab-survival')),
          )
          .properties
          .selected,
      isTrue,
    );
    await swipe('survival', false);
    final result = find.text('2.325 kg/day\nfor 25,000 shrimp · DOC 23');
    await reveal(tester, result);
    expect(result, findsOneWidget);
    await reveal(tester, find.byKey(const ValueKey('calculator-doc')));
    expect(
      tester
          .widget<TextField>(
            inActiveList(tester, find.byKey(const ValueKey('calculator-doc'))),
          )
          .controller!
          .text,
      '23',
    );
    await swipe('blindFeed', false);
    await reveal(tester, find.byKey(const ValueKey('calculator-population')));
    expect(
      tester
          .widget<TextField>(
            inActiveList(
              tester,
              find.byKey(const ValueKey('calculator-population')),
            ),
          )
          .controller!
          .text,
      '100000',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'legacy Tiger feed link now uses Vannamei and chart opens separately',
    (tester) async {
      await open(tester, '/feed?species=tiger');
      await enter(tester, 'count', '50');
      await enter(tester, 'population', '100000');
      await tapText(tester, 'Calculate');
      expect(
        find.text(
          '54.00 kg of feed is required daily for 1,00,000 shrimp at 50 count.',
        ),
        findsOneWidget,
      );
      await tapText(tester, 'View feeding chart');
      expect(find.byType(DataTable), findsOneWidget);
      await tester.tap(find.byTooltip('Close chart'));
      await tester.pumpAndSettle();
      expect(find.byType(DataTable), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('Monodon'), findsNothing);
      await tapText(tester, 'Biomass Calculator');
      expect(appRouter.state.uri.queryParameters, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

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
        'Estimated shrimp biomass is 2,000.00 kg at 50 count with 54.00 kg '
        'of daily feed.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('legacy Tiger density link uses Vannamei depth and units', (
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
    await tapText(tester, 'Metres');
    expect(find.byKey(const ValueKey('calculator-depth')), findsOneWidget);
    await enter(tester, 'area', '1');
    await enter(tester, 'population', '100000');
    await enter(tester, 'depth', '2');
    await tapText(tester, 'Calculate');
    expect(find.text('Stocking density is 12.36 shrimp/m³.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(appRouter.state.uri.toString(), '/farmer/calculator');
    expect(tester.takeException(), isNull);
  });

  testWidgets('product amount uses acres, feet, ppm and product type', (
    tester,
  ) async {
    await open(tester, '/productAmount');
    expect(find.byKey(const ValueKey('calculator-count')), findsNothing);
    expect(find.text('Product Usage Amount'), findsNothing);
    expect(find.text('Formula'), findsNothing);
    expect(find.text('Descriptions'), findsNothing);

    final productType = find.byKey(const ValueKey('calculator-product-type'));
    await reveal(tester, productType);
    expect(find.text('Product type'), findsOneWidget);
    expect(find.text('Liquid'), findsOneWidget);
    expect(find.text('acres'), findsOneWidget);
    expect(find.text('ft'), findsOneWidget);
    expect(find.text('ppm'), findsOneWidget);

    await enter(tester, 'area', '1');
    await enter(tester, 'depth', '1');
    await enter(tester, 'dosage', '25');
    await tapText(tester, 'Calculate');
    expect(find.text('Product usage amount\n30.84 L'), findsOneWidget);
    expect(find.text('View feeding chart'), findsNothing);
    expect(find.text('How this was calculated'), findsNothing);

    final learnMore = find.byKey(
      const ValueKey('calculator-dosage-learn-more'),
    );
    await reveal(tester, learnMore);
    await tester.tap(learnMore);
    await tester.pumpAndSettle();
    expect(find.text('Product Usage Amount'), findsOneWidget);
    expect(find.text('Formula'), findsOneWidget);
    expect(find.text('Descriptions'), findsOneWidget);
    expect(find.textContaining('interfere with water quality'), findsOneWidget);
    expect(
      find.textContaining('converts them to square metres'),
      findsOneWidget,
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('calculator-dosage-sheet')))
          .height,
      closeTo(320, 1),
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await reveal(tester, productType);
    await tester.tap(productType);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solid').last);
    await tester.pumpAndSettle();
    await tapText(tester, 'Calculate');
    expect(find.text('Product usage amount\n30.84 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disinfectant calculator accounts for purity and bag size', (
    tester,
  ) async {
    await open(tester, '/productAmount');
    final option = find.byKey(const ValueKey('calculator-disinfectant-option'));
    await reveal(tester, option);
    await tester.tap(option);
    await tester.pumpAndSettle();

    expect(find.text('Disinfectant dosage calculator'), findsOneWidget);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('calculator-disinfectant-sheet')))
          .height,
      closeTo(320, 1),
    );

    Future<void> enterSheet(String key, String value) async {
      final target = find.byKey(ValueKey('calculator-disinfectant-$key'));
      await Scrollable.ensureVisible(tester.element(target), alignment: .5);
      await tester.pumpAndSettle();
      await tester.enterText(target, value);
      await tester.pump();
    }

    await enterSheet('area', '1');
    await enterSheet('depth', '5');
    await enterSheet('chlorine', '30');
    await enterSheet('target', '25');
    final bag = tester.widget<TextField>(
      find.byKey(const ValueKey('calculator-disinfectant-bag')),
    );
    expect(bag.controller!.text, '25');

    final calculate = find.byKey(
      const ValueKey('calculator-disinfectant-calculate'),
    );
    await Scrollable.ensureVisible(tester.element(calculate), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(calculate);
    await tester.pumpAndSettle();

    final result = find.byKey(const ValueKey('calculator-disinfectant-result'));
    await Scrollable.ensureVisible(tester.element(result), alignment: .5);
    await tester.pumpAndSettle();
    expect(find.text('61,67,409.20 L'), findsOneWidget);
    expect(find.text('154.19 kg'), findsOneWidget);
    expect(find.text('513.95 kg'), findsOneWidget);
    expect(find.text('20.56'), findsOneWidget);
    expect(find.text('21 bags'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('calculator layouts fit narrow screens with larger text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final suffix in [
      '',
      '/feed',
      '/blindFeed',
      '/survival',
      '/biomass',
      '/density',
      '/productAmount',
    ]) {
      await open(tester, suffix);
      tester.view.physicalSize = const Size(320, 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: suffix);
      final scroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(scroll, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: suffix);
    }
  });
}
