import 'dart:io';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/store_monthly_consumption_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _december = '2026-12-01';
const _november = '2026-11-01';

StoreMonthlyPond _pond({bool longName = false}) => StoreMonthlyPond({
  'pond_id': 'a',
  'pond_name': longName
      ? 'North nursery · Pond A extension with a long descriptive name'
      : 'Pond A',
  'total_cost': 18230,
  'entry_count': 8,
});

// Deliberately unordered: the detail must show all expense sources, newest first.
List<Map<String, dynamic>> _entries({bool longNames = false}) => [
  {
    'id': 'pl',
    'date': '2026-12-01',
    'category': 'PL',
    'description': 'Vannamei PL stocking',
    'amount': 10000,
  },
  {
    'id': 'treatment',
    'date': '2026-12-10',
    'category': 'Minerals',
    'description': longNames
        ? 'Calcium and magnesium mineral treatment for the north nursery extension'
        : 'Pond mineral mix',
    'quantity': 4,
    'unit': 'kg',
    'amount': 1200,
  },
  {
    'id': 'preparation',
    'date': '2026-12-02',
    'category': 'Pond preparation',
    'description': 'Pond drying and preparation',
    'amount': 2000,
  },
  {
    'id': 'credit',
    'date': '2026-12-12',
    'category': 'Other expenses',
    'description': 'Electricity billing credit',
    'amount': -250,
  },
  {
    'id': 'transport',
    'date': '2026-12-03',
    'category': 'Transportation',
    'description': 'Feed delivery',
    'amount': 350,
  },
  {
    'id': 'labour',
    'date': '2026-12-11',
    'category': 'Other expenses',
    'description': 'Pond labour',
    'amount': 1800,
  },
  {
    'id': 'feed',
    'date': '2026-12-09',
    'category': 'Feed',
    'description': longNames
        ? 'Avanthi premium nursery feed with a long product description · Feed 3'
        : 'Avanthi · Feed 3',
    'quantity': 45,
    'unit': 'kg',
    'amount': 2880,
  },
  {
    'id': 'probiotic',
    'date': '2026-12-08',
    'category': 'Probiotics',
    'description': 'Soil probiotic',
    'quantity': 0.5,
    'unit': 'L',
    'amount': 250,
  },
];

StoreMonthlyConsumption _report(
  String month, {
  bool permission = true,
  bool unknownPrice = false,
  bool longNames = false,
}) {
  final empty = month != _december || !permission;
  final entries = empty
      ? <Map<String, dynamic>>[]
      : _entries(longNames: longNames);
  if (unknownPrice) {
    entries.where((entry) => entry['id'] == 'treatment').single.addAll({
      'amount': null,
      'has_unpriced': true,
    });
  }
  final total = entries.fold<num>(
    0,
    (sum, entry) => sum + (entry['amount'] as num? ?? 0),
  );
  return StoreMonthlyConsumption({
    'month': month,
    'months': [_december, _november],
    'can_view_financials': permission,
    'partial_access': false,
    'ponds': empty
        ? []
        : [
            {
              ..._pond(longName: longNames).data,
              'total_cost': total,
              'entry_count': entries.length,
              'has_unpriced': unknownPrice,
            },
          ],
    'entries': [
      for (final entry in entries)
        {...entry, 'pond_id': 'a', 'pond_name': 'Pond A'},
    ],
  });
}

bool _fontsLoaded = false;

Future<void> _loadFonts(WidgetTester tester) async {
  if (_fontsLoaded) return;
  await tester.runAsync(() async {
    for (final name in ['Noto Sans', 'Discussion Sans']) {
      final loader = FontLoader(name);
      for (final weight in ['Regular', 'Medium', 'Bold']) {
        loader.addFont(
          Future.value(
            ByteData.sublistView(
              await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
            ),
          ),
        );
      }
      await loader.load();
    }
  });
  _fontsLoaded = true;
}

Future<void> _pump(
  WidgetTester tester, {
  double width = 390,
  double height = 1100,
  double scale = 1,
  bool permission = true,
  bool unknownPrice = false,
  bool longNames = false,
  List<StorePondMonthQuery>? queries,
  Future<StoreMonthlyConsumption> Function(StorePondMonthQuery)? load,
}) async {
  await _loadFonts(tester);
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storeMonthlyPondConsumptionProvider.overrideWith((ref, query) async {
          queries?.add(query);
          if (load != null) return load(query);
          return _report(
            query.month,
            permission: permission,
            unknownPrice: unknownPrice,
            longNames: longNames,
          );
        }),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: StoreMonthlyPondScreen(
          farmId: 'farm',
          month: _december,
          pond: _pond(longName: longNames),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _row(String id) => find.byKey(ValueKey('store-pond-month-entry-$id'));

Future<void> _showRow(WidgetTester tester, String id) async {
  await tester.scrollUntilVisible(
    _row(id),
    120,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Finder get _categorySelector =>
    find.byKey(const ValueKey('store-pond-category-selector'));

Future<void> _selectCategory(WidgetTester tester, String label) async {
  await tester.tap(_categorySelector);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

String? _selectedCategory(WidgetTester tester) =>
    tester.widget<AquaDropdownButton<String>>(_categorySelector).value;

Future<String?> _displayedTotal(WidgetTester tester) async {
  final footer = find.byKey(const ValueKey('store-pond-month-footer-total'));
  await tester.scrollUntilVisible(
    footer,
    120,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  return tester.widget<Text>(footer).data;
}

void main() {
  testWidgets('compact statement lists every monthly expense, newest first', (
    tester,
  ) async {
    await _pump(tester);
    final ordered = [
      'credit',
      'labour',
      'treatment',
      'feed',
      'probiotic',
      'transport',
      'preparation',
      'pl',
    ];
    var previousBottom = 0.0;
    for (final id in ordered) {
      expect(_row(id), findsOneWidget);
      final box = tester.getRect(_row(id));
      expect(box.top, greaterThanOrEqualTo(previousBottom));
      previousBottom = box.bottom;
      final entry = _entries().singleWhere((entry) => entry['id'] == id);
      expect(
        find.descendant(
          of: _row(id),
          matching: find.text(entry['description'] as String),
        ),
        findsOneWidget,
      );
    }
    expect(find.text('Date'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('₹18,230.00'), findsWidgets);
    expect(find.textContaining('4 kg'), findsOneWidget);
    expect(find.textContaining('45 kg'), findsOneWidget);
    expect(find.textContaining('0.5 L'), findsOneWidget);
    expect(
      find.descendant(
        of: _row('credit'),
        matching: find.textContaining(RegExp(r'-.*250\.00')),
      ),
      findsOneWidget,
    );
    expect(find.text('Entries'), findsNothing);
    expect(find.text('Recorded entries'), findsNothing);
    expect(find.textContaining('8 entries'), findsNothing);
    expect(find.text('How totals are calculated'), findsNothing);
    expect(find.textContaining('Nursery transfers move'), findsNothing);
    expect(find.text('Category breakdown'), findsNothing);
    expect(
      find.byKey(const ValueKey('store-pond-month-breakdown')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('category is left and month right with slim accessible filters', (
    tester,
  ) async {
    await _pump(tester);
    final selector = find.byKey(const ValueKey('store-pond-month-selector'));
    final face = find.byKey(const ValueKey('store-pond-month-selector-face'));
    final categoryFace = find.byKey(
      const ValueKey('store-pond-category-selector-face'),
    );
    expect(tester.getSize(selector).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(face).height, closeTo(32, 0.1));
    expect(tester.getSize(_categorySelector).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(categoryFace).height, closeTo(32, 0.1));
    expect(
      tester.getCenter(_categorySelector).dy,
      closeTo(tester.getCenter(selector).dy, 1),
    );
    expect(
      tester.getRect(_categorySelector).right,
      lessThan(tester.getRect(selector).left),
    );
    expect(_selectedCategory(tester), '__all__');
    expect(
      tester
          .widget<AquaDropdownButton<String>>(_categorySelector)
          .items
          .map((item) => item.value),
      unorderedEquals([
        '__all__',
        'PL',
        'Minerals',
        'Pond preparation',
        'Other expenses',
        'Transportation',
        'Feed',
        'Probiotics',
      ]),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'one summary follows all expenses and no total appears at the top',
    (tester) async {
      await _pump(tester);
      expect(
        find.byKey(const ValueKey('store-pond-month-total')),
        findsNothing,
      );
      expect(await _displayedTotal(tester), '₹18,230.00');
      expect(find.text('Monthly expenses'), findsOneWidget);
      expect(find.text('₹18,230.00'), findsOneWidget);
      final footer = find.byKey(
        const ValueKey('store-pond-month-footer-total'),
      );
      expect(
        tester.getRect(_row('pl')).bottom,
        lessThanOrEqualTo(tester.getRect(footer).top),
      );
      await _selectCategory(tester, 'Feed');
      expect(await _displayedTotal(tester), '₹2,880.00');
      expect(
        find.byKey(const ValueKey('store-pond-month-total')),
        findsNothing,
      );
      expect(find.text('Category expenses'), findsOneWidget);
      expect(find.text('Monthly expenses'), findsNothing);
      expect(
        tester.getRect(_row('feed')).bottom,
        lessThanOrEqualTo(tester.getRect(footer).top),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category filters all rows and totals without refetching the month',
    (tester) async {
      final queries = <StorePondMonthQuery>[];
      await _pump(tester, queries: queries);
      await _selectCategory(tester, 'Feed');
      expect(_selectedCategory(tester), 'Feed');
      expect(_row('feed'), findsOneWidget);
      for (final id in ['credit', 'labour', 'treatment', 'probiotic', 'pl']) {
        expect(_row(id), findsNothing);
      }
      expect(await _displayedTotal(tester), '₹2,880.00');
      expect(find.text('Category expenses'), findsWidgets);
      expect(find.text('Monthly expenses'), findsNothing);
      expect(queries, hasLength(1));
      await _selectCategory(tester, 'All categories');
      expect(_selectedCategory(tester), '__all__');
      expect(await _displayedTotal(tester), '₹18,230.00');
      expect(_row('credit'), findsOneWidget);
      expect(_row('pl'), findsOneWidget);
      expect(queries, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category totals retain negative credits and newest first order',
    (tester) async {
      await _pump(tester);
      await _selectCategory(tester, 'Other expenses');
      expect(_row('credit'), findsOneWidget);
      expect(_row('labour'), findsOneWidget);
      expect(_row('feed'), findsNothing);
      expect(await _displayedTotal(tester), '₹1,550.00');
      expect(
        tester.getRect(_row('credit')).bottom,
        lessThanOrEqualTo(tester.getRect(_row('labour')).top),
      );
      expect(
        find.descendant(
          of: _row('credit'),
          matching: find.textContaining(RegExp(r'-.*250\.00')),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unpriced category does not show another category cost or zero', (
    tester,
  ) async {
    await _pump(tester, unknownPrice: true);
    await _selectCategory(tester, 'Minerals');
    expect(_row('treatment'), findsOneWidget);
    expect(_row('feed'), findsNothing);
    expect(await _displayedTotal(tester), 'Price unavailable');
    expect(find.text('Known category expenses'), findsWidgets);
    expect(find.text('₹0.00'), findsNothing);
    expect(find.text('₹17,030.00'), findsNothing);
    await _selectCategory(tester, 'Feed');
    expect(await _displayedTotal(tester), '₹2,880.00');
    expect(find.text('Category expenses'), findsWidgets);
    expect(find.text('Known category expenses'), findsNothing);
    expect(find.text('Some prices unavailable.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mixed priced category qualifies its known amount', (
    tester,
  ) async {
    await _pump(
      tester,
      load: (query) async {
        final report = _report(query.month, unknownPrice: true);
        return StoreMonthlyConsumption({
          ...report.data,
          'ponds': [
            {
              ...report.ponds.single.data,
              'total_cost': report.total + 300,
              'entry_count': report.entries.length + 1,
            },
          ],
          'entries': [
            ...report.entries.map((entry) => entry.data),
            {
              'id': 'priced-mineral',
              'pond_id': 'a',
              'pond_name': 'Pond A',
              'date': '2026-12-09',
              'category': 'Minerals',
              'description': 'Calcium mineral mix',
              'quantity': 1,
              'unit': 'kg',
              'amount': 300,
            },
          ],
        });
      },
    );
    await _selectCategory(tester, 'Minerals');
    expect(_row('treatment'), findsOneWidget);
    expect(_row('priced-mineral'), findsOneWidget);
    expect(_row('feed'), findsNothing);
    expect(await _displayedTotal(tester), '₹300.00');
    expect(find.text('Known category expenses'), findsWidgets);
    expect(find.text('Some prices unavailable.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing category after refresh falls back to all categories', (
    tester,
  ) async {
    var refreshed = false;
    await _pump(
      tester,
      load: (query) async {
        final report = _report(query.month);
        if (!refreshed) return report;
        return StoreMonthlyConsumption({
          ...report.data,
          'ponds': [
            {...report.ponds.single.data, 'total_cost': 2880, 'entry_count': 1},
          ],
          'entries': [
            report.entries.singleWhere((entry) => entry.id == 'feed').data,
          ],
        });
      },
    );
    await _selectCategory(tester, 'Minerals');
    expect(_selectedCategory(tester), 'Minerals');
    refreshed = true;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(StoreMonthlyPondScreen)),
    );
    container.invalidate(
      storeMonthlyPondConsumptionProvider((
        farmId: 'farm',
        month: _december,
        pondId: 'a',
      )),
    );
    await tester.pumpAndSettle();
    expect(_selectedCategory(tester), '__all__');
    expect(_row('feed'), findsOneWidget);
    expect(_row('treatment'), findsNothing);
    expect(await _displayedTotal(tester), '₹2,880.00');
    expect(find.text('Monthly expenses'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'changing month resets category, queries same pond and displays empty month',
    (tester) async {
      final queries = <StorePondMonthQuery>[];
      await _pump(tester, queries: queries);
      await _selectCategory(tester, 'Feed');
      expect(_selectedCategory(tester), 'Feed');
      await tester.tap(find.byKey(const ValueKey('store-pond-month-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('November 2026').last);
      await tester.pumpAndSettle();
      expect(queries.last, (farmId: 'farm', month: _november, pondId: 'a'));
      expect(_selectedCategory(tester), '__all__');
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(
        find.text('No recorded pond expenses in this month.'),
        findsOneWidget,
      );
      expect(_row('feed'), findsNothing);
      expect(
        find.byKey(const ValueKey('store-pond-month-footer-total')),
        findsOneWidget,
      );
      expect(find.text('₹0.00'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('store-pond-month-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('December 2026').last);
      await tester.pumpAndSettle();
      expect(queries.last, (farmId: 'farm', month: _december, pondId: 'a'));
      expect(_selectedCategory(tester), '__all__');
      expect(_row('feed'), findsOneWidget);
      expect(_row('treatment'), findsOneWidget);
      expect(find.text('₹18,230.00'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unknown treatment price stays unknown in row and monthly total',
    (tester) async {
      await _pump(tester, unknownPrice: true);
      expect(find.text('Known monthly expenses'), findsWidgets);
      expect(find.text('₹17,030.00'), findsWidgets);
      expect(
        find.descendant(
          of: _row('treatment'),
          matching: find.text('Price unavailable'),
        ),
        findsOneWidget,
      );
      expect(find.text('₹0.00'), findsNothing);
      expect(find.text('Price unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'restricted detail does not present financial data as empty or zero',
    (tester) async {
      await _pump(tester, permission: false);
      expect(
        find.textContaining('Financial access is required'),
        findsOneWidget,
      );
      expect(
        find.text('No recorded pond expenses in this month.'),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('store-pond-month-footer-total')),
        findsNothing,
      );
      expect(find.text('₹0.00'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a month with only unpriced expenses never presents a zero total',
    (tester) async {
      await _pump(
        tester,
        load: (query) async {
          final report = _report(query.month, unknownPrice: true);
          return StoreMonthlyConsumption({
            ...report.data,
            'ponds': [
              {...report.ponds.single.data, 'total_cost': 0, 'entry_count': 1},
            ],
            'entries': [
              report.entries
                  .singleWhere((entry) => entry.id == 'treatment')
                  .data,
            ],
          });
        },
      );
      expect(await _displayedTotal(tester), 'Price unavailable');
      expect(find.text('Known monthly expenses'), findsWidgets);
      expect(find.text('₹0.00'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('detail failure retries the selected pond and month', (
    tester,
  ) async {
    var failed = true;
    final queries = <StorePondMonthQuery>[];
    await _pump(
      tester,
      queries: queries,
      load: (query) async {
        if (failed) throw const FormatException('Monthly statement offline');
        return _report(query.month);
      },
    );
    expect(find.text('Monthly statement offline'), findsOneWidget);
    failed = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(queries, hasLength(2));
    expect(queries.last, (farmId: 'farm', month: _december, pondId: 'a'));
    expect(_row('feed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('long labels wrap safely at 320px and text scale $scale', (
      tester,
    ) async {
      await _pump(
        tester,
        width: 320,
        height: 844,
        scale: scale,
        longNames: true,
        unknownPrice: true,
      );
      expect(tester.takeException(), isNull);
      for (final id in ['treatment', 'feed', 'pl']) {
        await _showRow(tester, id);
        expect(_row(id), findsOneWidget);
        final bounds = tester.getRect(_row(id));
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(320));
        final description =
            _entries(
                  longNames: true,
                ).singleWhere((entry) => entry['id'] == id)['description']
                as String;
        expect(
          tester
              .renderObject<RenderParagraph>(find.text(description))
              .didExceedMaxLines,
          isFalse,
          reason: 'Long expense names should wrap without truncation.',
        );
        expect(tester.takeException(), isNull);
      }
      await _selectCategory(tester, 'Pond preparation');
      expect(_selectedCategory(tester), 'Pond preparation');
      expect(_row('preparation'), findsOneWidget);
      expect(_row('feed'), findsNothing);
      expect(await _displayedTotal(tester), '₹2,000.00');
      expect(tester.takeException(), isNull);
    });
  }
}
