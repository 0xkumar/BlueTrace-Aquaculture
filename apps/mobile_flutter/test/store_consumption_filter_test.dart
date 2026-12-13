import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/features/farmer/store_monthly_consumption_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

StoreMonthlyConsumption report(
  String month, {
  bool permission = true,
  bool unpriced = false,
  bool partialAccess = false,
}) => StoreMonthlyConsumption({
  'month': month,
  'months': {month, '2026-12-01', '2026-11-01'}.toList()
    ..sort((a, b) => b.compareTo(a)),
  'can_view_financials': permission,
  'partial_access': partialAccess,
  'ponds': month == '2026-12-01' && permission
      ? [
          {
            'pond_id': 'a',
            'pond_name': 'Pond A',
            'total_cost': 150,
            'entry_count': 2,
            'has_unpriced': unpriced,
          },
        ]
      : [],
  'entries': month == '2026-12-01' && permission
      ? [
          {
            'id': 'app',
            'pond_id': 'a',
            'pond_name': 'Pond A',
            'date': '2026-12-01',
            'category': 'Probiotics',
            'description': 'Bio',
            'quantity': 1,
            'unit': 'L',
            'amount': 50,
          },
          {
            'id': 'pl',
            'pond_id': 'a',
            'pond_name': 'Pond A',
            'date': '2026-12-02',
            'category': 'PL',
            'description': 'PL including transport',
            'amount': 100,
          },
        ]
      : [],
});

void main() {
  for (final width in [320.0, 390.0, 800.0]) {
    testWidgets('monthly selector, empty month and detail work at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? month;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeMonthlyConsumptionProvider.overrideWith(
              (ref, query) async =>
                  report(query.month ?? '2026-12-01', unpriced: true),
            ),
            storeMonthlyPondConsumptionProvider.overrideWith(
              (ref, query) async => report(query.month),
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            builder: (_, child) => MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, setState) => ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    StoreMonthlyConsumptionView(
                      farmId: 'farm',
                      selectedMonth: month,
                      onMonthChanged: (value) => setState(() => month = value),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dec 2026'), findsOneWidget);
      expect(find.text('Monthly expenses'), findsOneWidget);
      expect(find.text('1 pond'), findsOneWidget);
      expect(find.textContaining('recorded entries'), findsNothing);
      expect(find.text('Pond'), findsOneWidget);
      expect(find.text('Entries'), findsNothing);
      expect(find.text('Recorded cost'), findsOneWidget);
      expect(find.textContaining('Known recorded cost'), findsOneWidget);
      expect(find.textContaining('batch'), findsNothing);
      expect(find.text('How totals are calculated'), findsNothing);
      expect(find.textContaining('Nursery transfers move'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('store-month-pond-a')));
      await tester.pumpAndSettle();
      expect(find.byType(StoreMonthlyPondScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('store-pond-month-footer-total')),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('store-pond-month-footer-total')),
            )
            .data,
        '₹150.00',
      );
      expect(find.textContaining('Nursery transfers move'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('PL including transport'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('PL including transport'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('store-month-selector-2026-12-01')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('November 2026'));
      await tester.pumpAndSettle();
      expect(month, '2026-11-01');
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(
        find.text('No recorded pond expenses in this month.'),
        findsOneWidget,
      );
      expect(find.text('Pond A'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('store-month-selector-2026-11-01')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('December 2026'));
      await tester.pumpAndSettle();
      expect(find.text('Pond A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('financial restriction is distinct from an empty month', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeMonthlyConsumptionProvider.overrideWith(
            (ref, query) async => report('2026-12-01', permission: false),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StoreMonthlyConsumptionView(
              farmId: 'farm',
              selectedMonth: null,
              onMonthChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Financial access is required'), findsOneWidget);
    expect(find.text('No recorded pond expenses in this month.'), findsNothing);
    expect(find.byKey(const ValueKey('store-month-total')), findsNothing);
  });

  testWidgets(
    'monthly report failure can retry without changing selected month',
    (tester) async {
      var failed = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeMonthlyConsumptionProvider.overrideWith((ref, query) async {
              if (failed) throw const FormatException('Monthly offline');
              return report(query.month!);
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: StoreMonthlyConsumptionView(
                farmId: 'farm',
                selectedMonth: '2026-11-01',
                onMonthChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Monthly offline'), findsOneWidget);
      failed = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(
        find.text('No recorded pond expenses in this month.'),
        findsOneWidget,
      );
    },
  );
}
