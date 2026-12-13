import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/purchase_history_period.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

List<StoreStockAddition> purchases() => [
  for (final r in [
    ('feed', 'X Brand · No. 2', 500, 30000, '2026-10-28'),
    ('mineral', 'Mineral mix', 50, 5000, '2026-10-28'),
    ('probiotic', 'Probiotic mix', 100, 25000, '2026-10-28'),
    ('older', 'X Brand · No. 2', 250, 15000, '2026-10-25'),
    ('september', 'Old purchase', 25, 1500, '2026-09-30'),
  ])
    StoreStockAddition({
      'id': r.$1,
      'name': r.$2,
      'category': 'Feed',
      'quantity': r.$3,
      'unit': 'kg',
      'total_cost': r.$4,
      'record_date': r.$5,
      'received_at': '${r.$5}T08:00:00Z',
    }),
];

Future<void> pumpHistory(
  WidgetTester t, {
  GlobalKey? boundary,
  List<StoreStockAddition>? rows,
  double width = 390,
  double textScale = 1,
}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        storePlPurchaseHistoryProvider('farm').overrideWith((ref) async => []),
        storeStockHistoryProvider(
          'farm',
        ).overrideWith((ref) async => rows ?? purchases()),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const StoreStockHistoryScreen(
            farm: FarmChoice('farm', 'Blue Farm'),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> openCalendar(WidgetTester t) async {
  await t.tap(find.byKey(const ValueKey('purchase-date-picker')));
  await t.pumpAndSettle();
  await t.tap(find.byKey(const ValueKey('purchase-period-customDate')));
  await t.pumpAndSettle();
  expect(find.byType(Dialog), findsOneWidget);
}

Future<void> chooseDate(WidgetTester t, String date) async {
  await openCalendar(t);
  await t.tap(find.byKey(ValueKey('purchase-date-$date')));
  await t.pumpAndSettle();
  expect(find.byType(Dialog), findsNothing);
}

Finder purchaseRowText(String id, String text) => find.descendant(
  of: find.byKey(ValueKey('purchase-row-$id')),
  matching: find.text(text),
);

void expectSelectedDate(WidgetTester t, String text) {
  expect(
    t.widget<Text>(find.byKey(const ValueKey('purchase-selected-date'))).data,
    text == 'All' ? 'All dates' : text,
  );
}

void main() {
  testWidgets('all purchase dates are included before a date is selected', (
    t,
  ) async {
    await pumpHistory(t);
    expect(
      find.byKey(const ValueKey('purchase-selected-date')),
      findsOneWidget,
    );
    expectSelectedDate(t, 'All');
    expect(find.byTooltip('Clear date filter'), findsNothing);
    expect(find.text('500 kg'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('purchase-heading-2026-10-28')),
      findsOneWidget,
    );
    final vertical = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('purchase-heading-2026-10-25')),
      160,
      scrollable: vertical,
    );
    expect(find.text('250 kg'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Old Purchase'),
      160,
      scrollable: vertical,
    );
    expect(find.text('30 Sep 2026'), findsOneWidget);
    expect(find.text('25 kg'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'custom date includes that day and later purchases; All restores history',
    (t) async {
      await pumpHistory(t);
      await openCalendar(t);
      expect(find.text('October 2026'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('purchase-date-dot-2026-10-28')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('purchase-date-dot-2026-10-25')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('purchase-date-dot-2026-10-26')),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('purchase-date-2026-10-25')));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expectSelectedDate(t, 'From 25 Oct 2026');
      expect(find.text('28 Oct 2026'), findsOneWidget);
      final vertical = find
          .descendant(
            of: find.byKey(const ValueKey('purchase-journal-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('purchase-row-older')),
        160,
        scrollable: vertical,
      );
      expect(purchaseRowText('older', '250 kg'), findsOneWidget);
      expect(purchaseRowText('older', '₹15,000.00'), findsOneWidget);
      expect(find.text('30 Sep 2026'), findsNothing);
      await chooseDate(t, '2026-10-29');
      expect(
        find.text('No purchases on or after 29 Oct 2026.'),
        findsOneWidget,
      );
      await openCalendar(t);
      await t.tap(find.byKey(const ValueKey('purchase-history-all-dates')));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Mineral Mix'), findsOneWidget);
      expect(find.text('Probiotic Mix'), findsOneWidget);
      expectSelectedDate(t, 'All');
      expect(find.byTooltip('Clear date filter'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('search includes older dates until a date is selected', (
    t,
  ) async {
    await pumpHistory(t);
    await t.enterText(
      find.byKey(const ValueKey('stock-history-search')),
      'Old',
    );
    await t.pumpAndSettle();
    expect(find.text('Old Purchase'), findsOneWidget);
    expect(find.text('30 Sep 2026'), findsOneWidget);
    expect(find.text('500 kg'), findsNothing);
    await chooseDate(t, '2026-10-28');
    expect(
      find.text('No matching purchases on or after 28 Oct 2026.'),
      findsOneWidget,
    );
    await t.tap(find.byTooltip('Clear date filter'));
    await t.pumpAndSettle();
    expectSelectedDate(t, 'All');
    expect(find.text('Old Purchase'), findsOneWidget);
    expect(
      t
          .widget<TextField>(find.byKey(const ValueKey('stock-history-search')))
          .controller!
          .text,
      'Old',
    );
  });

  testWidgets('cancelling the calendar keeps the default all dates filter', (
    t,
  ) async {
    await pumpHistory(t);
    await openCalendar(t);
    await t.tap(find.byTooltip('Previous month'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expectSelectedDate(t, 'All');
    expect(find.byTooltip('Clear date filter'), findsNothing);
    expect(find.text('500 kg'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('stock-history-search')),
      'Old',
    );
    await t.pumpAndSettle();
    expect(find.text('Old Purchase'), findsOneWidget);
  });

  for (final width in [320.0, 390.0]) {
    for (final textScale in [1.0, 1.5]) {
      testWidgets(
        'date and category filters stay accessible at width $width and text scale $textScale',
        (t) async {
          await pumpHistory(t, width: width, textScale: textScale);
          final calendar = find.byKey(const ValueKey('purchase-date-picker'));
          final category = find.byKey(
            const ValueKey('purchase-category-picker'),
          );
          final label = find.byKey(const ValueKey('purchase-selected-date'));
          void expectAccessibleFilters() {
            final calendarRect = t.getRect(calendar);
            final categoryRect = t.getRect(category);
            final labelRect = t.getRect(label);
            for (final rect in [calendarRect, categoryRect]) {
              expect(rect.left, greaterThanOrEqualTo(16));
              expect(rect.right, lessThanOrEqualTo(width - 16));
              expect(rect.height, greaterThanOrEqualTo(44));
              expect(rect.top, greaterThanOrEqualTo(0));
              expect(rect.bottom, lessThanOrEqualTo(844));
            }
            expect(calendarRect.overlaps(categoryRect), isFalse);
            expect(calendarRect.contains(labelRect.center), isTrue);
            final clear = find.byTooltip('Clear date filter');
            if (clear.evaluate().isNotEmpty) {
              final clearRect = t.getRect(clear);
              expect(clearRect.overlaps(calendarRect), isFalse);
              expect(clearRect.overlaps(categoryRect), isFalse);
              expect(clearRect.right, lessThanOrEqualTo(width - 16));
              expect(clearRect.bottom, lessThanOrEqualTo(844));
            }
            expect(t.takeException(), isNull);
          }

          expectSelectedDate(t, 'All');
          expectAccessibleFilters();
          await chooseDate(t, '2026-10-25');
          expectSelectedDate(t, 'From 25 Oct 2026');
          expect(find.byTooltip('Clear date filter'), findsOneWidget);
          expectAccessibleFilters();
          await t.tap(find.byTooltip('Clear date filter'));
          await t.pumpAndSettle();
          expectSelectedDate(t, 'All');
          expect(purchaseRowText('feed', '500 kg'), findsOneWidget);
          expect(find.byTooltip('Clear date filter'), findsNothing);
          expectAccessibleFilters();
        },
      );
    }
  }

  testWidgets(
    'search combines with custom start date; calendar dots retain all dates',
    (t) async {
      await pumpHistory(t);
      await t.enterText(
        find.byKey(const ValueKey('stock-history-search')),
        'mineral',
      );
      await t.pumpAndSettle();
      expect(find.text('Mineral Mix'), findsOneWidget);
      expect(purchaseRowText('mineral', '₹5,000.00'), findsOneWidget);
      await openCalendar(t);
      expect(
        find.byKey(const ValueKey('purchase-date-dot-2026-10-25')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('purchase-date-2026-10-25')));
      await t.pumpAndSettle();
      expect(find.text('Mineral Mix'), findsOneWidget);
      expect(find.text('Probiotic Mix'), findsNothing);
      await chooseDate(t, '2026-10-29');
      expect(
        find.text('No matching purchases on or after 29 Oct 2026.'),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Clear search'));
      await t.pumpAndSettle();
      expect(
        find.text('No purchases on or after 29 Oct 2026.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('popup month navigation and cancel preserve the current filter', (
    t,
  ) async {
    await pumpHistory(t);
    await openCalendar(t);
    await t.tap(find.byTooltip('Previous month'));
    await t.pumpAndSettle();
    expect(find.text('September 2026'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('purchase-date-dot-2026-09-30')),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('purchase-date-2026-09-30')));
    await t.pumpAndSettle();
    expectSelectedDate(t, 'From 30 Sep 2026');
    final vertical = find
        .descendant(
          of: find.byKey(const ValueKey('purchase-journal-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    await t.scrollUntilVisible(
      find.text('Old Purchase'),
      160,
      scrollable: vertical,
    );
    expect(
      find.byKey(const ValueKey('purchase-heading-2026-09-30')),
      findsOneWidget,
    );
    await openCalendar(t);
    await t.tap(find.byTooltip('Next month'));
    await t.pumpAndSettle();
    expect(find.text('October 2026'), findsOneWidget);
    // Dismiss without choosing a day.
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expectSelectedDate(t, 'From 30 Sep 2026');
    expect(find.text('Old Purchase'), findsOneWidget);
  });

  testWidgets(
    'legacy missing date and price stay unknown; liquid units remain accurate',
    (t) async {
      await pumpHistory(
        t,
        rows: [
          StoreStockAddition({
            'id': 'legacy',
            'name': 'Liquid supplement',
            'category': 'Supplements',
            'quantity': 5,
            'unit': 'L',
          }),
        ],
      );
      expect(find.text('Date not recorded'), findsOneWidget);
      expect(find.text('5 L'), findsOneWidget);
      expect(purchaseRowText('legacy', '—'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('purchase-journal-summary')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('purchase-journal-total')),
        findsNothing,
      );
      expect(
        t
            .widget<Text>(
              find.byKey(const ValueKey('purchase-day-total-unknown')),
            )
            .data,
        '—',
      );
      expect(
        find.byKey(const ValueKey('purchase-ledger-table-unknown')),
        findsOneWidget,
      );
      await openCalendar(t);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey &&
              (w.key as ValueKey).value.toString().startsWith(
                'purchase-date-dot-',
              ),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('empty history still opens a small date picker', (t) async {
    await pumpHistory(t, rows: []);
    expect(find.text('No purchases yet.'), findsOneWidget);
    expect(find.byKey(const ValueKey('purchase-calendar')), findsNothing);
    await openCalendar(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('period dropdown has all five options in the requested order', (
    t,
  ) async {
    await pumpHistory(t);
    expectSelectedDate(t, 'All');
    await t.tap(find.byKey(const ValueKey('purchase-date-picker')));
    await t.pumpAndSettle();
    expect(
      t
          .widgetList<PopupMenuItem<PurchaseHistoryPeriod>>(
            find.byType(PopupMenuItem<PurchaseHistoryPeriod>),
          )
          .map((item) => item.value!.label),
      ['All', '1 Month', '3 Months', '6 Months', 'Custom Date'],
    );
  });

  for (final period in [
    PurchaseHistoryPeriod.oneMonth,
    PurchaseHistoryPeriod.threeMonths,
    PurchaseHistoryPeriod.sixMonths,
  ]) {
    testWidgets(
      '${period.label} includes its boundary and excludes older dates',
      (t) async {
        final farmDay = DateTime.now().toUtc().add(
          const Duration(hours: 5, minutes: 30),
        );
        final cutoff = period.startDate(farmDay)!;
        final earlier = cutoff.subtract(const Duration(days: 1));
        StoreStockAddition receipt(String id, DateTime? date) =>
            StoreStockAddition({
              'id': id,
              'name': 'Product $id',
              'category': 'Feed',
              'quantity': 1,
              'unit': 'kg',
              if (date != null)
                'record_date': date.toIso8601String().split('T').first,
            });
        await pumpHistory(
          t,
          rows: [
            receipt('boundary', cutoff),
            receipt('older', earlier),
            receipt('unknown', null),
          ],
        );
        await t.tap(find.byKey(const ValueKey('purchase-date-picker')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(ValueKey('purchase-period-${period.name}')));
        await t.pumpAndSettle();
        expectSelectedDate(t, period.label);
        expect(
          find.byKey(const ValueKey('purchase-row-boundary')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('purchase-row-older')), findsNothing);
        expect(
          find.byKey(const ValueKey('purchase-row-unknown')),
          findsNothing,
        );

        // Cancelling a custom selection preserves the current preset.
        await openCalendar(t);
        await t.tapAt(const Offset(5, 5));
        await t.pumpAndSettle();
        expectSelectedDate(t, period.label);
        expect(
          find.byKey(const ValueKey('purchase-row-boundary')),
          findsOneWidget,
        );
        await t.enterText(
          find.byKey(const ValueKey('stock-history-search')),
          'unknown',
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('purchase-row-unknown')),
          findsNothing,
        );
        await t.tap(find.byTooltip('Clear date filter'));
        await t.pumpAndSettle();
        expectSelectedDate(t, 'All');
        expect(
          find.byKey(const ValueKey('purchase-row-unknown')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  if (Platform.environment['BLUETRACE_CAPTURE_PURCHASE_HISTORY'] == '1') {
    testWidgets('capture implemented purchase history and popup', (t) async {
      await t.runAsync(() async {
        final fonts = FontLoader('Noto Sans');
        for (final weight in ['Regular', 'Bold']) {
          fonts.addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
                ).readAsBytes(),
              ),
            ),
          );
        }
        await fonts.load();
        final icons = FontLoader('MaterialIcons');
        icons.addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytes(),
            ),
          ),
        );
        await icons.load();
      });
      final boundary = GlobalKey();
      await pumpHistory(t, boundary: boundary);
      Future<void> capture(String name) async {
        final renderBoundary =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        // Repaint retained layers too so every capture includes the fixed page
        // title and search field, including after the dialog is dismissed.
        void repaint(RenderObject object) {
          object.markNeedsPaint();
          object.visitChildren(repaint);
        }

        repaint(renderBoundary);
        await t.pump();
        await t.pumpAndSettle();
        await t.runAsync(() async {
          final pic = await renderBoundary.toImage(pixelRatio: 2);
          final bytes = await pic.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory(
            Platform.environment['BLUETRACE_PURCHASE_HISTORY_CAPTURE_DIR'] ??
                '../../preview/purchase-history',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          pic.dispose();
        });
      }

      await capture('implemented-first-page');
      await openCalendar(t);
      await capture('calendar-popup');
      await t.tap(find.byKey(const ValueKey('purchase-date-2026-10-28')));
      await t.pumpAndSettle();
      await capture('filtered-date');
    });
  }
}
