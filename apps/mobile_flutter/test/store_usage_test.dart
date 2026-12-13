import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_usage.dart';
import 'package:aqualedger_mobile/features/farmer/store_pond_usage_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> feed(String date, int size, double quantity, num? cost) =>
    {
      'activity_date': date,
      'name': 'Avanthi · Feed $size',
      'source': 'Feed',
      'category': 'Feed',
      'brand': 'Avanthi',
      'feed_number': size,
      'quantity': quantity,
      'unit': 'kg',
      'cost': cost,
    };
StoreCropReport report(
  List<Map<String, dynamic>> rows, {
  Map<String, num> expenses = const {},
  Map<String, num> transfers = const {},
  String? origin,
}) => StoreCropReport({
  'pond_name': 'Pond One',
  'stocking_date': '2026-10-01',
  'culture_origin_date': origin,
  'end_date': '2026-10-20',
  'rows': rows,
  'expenses': expenses,
  'transfers': transfers,
});
void main() {
  test(
    'weekly feed combines sizes, weights and preserved costs with exactly seven days',
    () {
      final r = report([
        feed('2026-10-01', 1, 50, 4800),
        feed('2026-10-01', 2, 50, 5250),
        feed('2026-10-08', 2, 100, 10500),
      ]);
      final weeks = r.weeks('Feed');
      expect(weeks.length, 2);
      expect(weeks.first.days.length, 7);
      expect(weeks.last.days.length, 7);
      expect(weeks.first.days.first.productNames, 'Avanthi (1 + 2)');
      expect(weeks.first.days.first.quantity, '100 kg');
      expect(weeks.first.days.first.cost, 10050);
      expect(weeks.first.days.first.doc, 0);
      expect(weeks.last.days.first.doc, 7);
      expect(weeks.first.cost, 10050);
      expect(weeks.last.cost, 10500);
      expect(weeks.first.days[1].rows, isEmpty);
    },
  );
  test(
    'nursery DOC uses biological origin while weeks start at this pond stocking',
    () {
      final week = report([
        feed('2026-10-01', 1, 5, 480),
      ], origin: '2026-09-21').weeks('Feed').single;
      expect(week.number, 1);
      expect(week.days.first.doc, 10);
      expect(week.days.last.doc, 16);
    },
  );
  test(
    'per-product totals separate feed sizes and combine repeat usage without repricing',
    () {
      final products = report([
        feed('2026-10-01', 1, 100, 9600),
        feed('2026-10-02', 1, 100, 10500),
        feed('2026-10-02', 2, 50, 5000),
      ]).products('Feed');
      expect(products.map((p) => p.name), ['Avanthi 1', 'Avanthi 2']);
      expect(products.first.quantity, '200 kg');
      expect(products.first.cost, 20100);
      expect(products.last.cost, 5000);
    },
  );
  test(
    'economics includes recorded PL, transportation, category inputs and signed nursery shares once',
    () {
      final r = report(
        [
          feed('2026-10-01', 1, 100, 10000),
          {
            'activity_date': '2026-10-01',
            'name': 'Bio',
            'source': 'Treatment',
            'category': 'Probiotics',
            'quantity': 2,
            'unit': 'kg',
            'cost': 200,
          },
          {
            'activity_date': '2026-10-01',
            'name': 'Mineral',
            'source': 'Treatment',
            'category': 'Minerals',
            'quantity': 1,
            'unit': 'kg',
            'cost': 100,
          },
        ],
        expenses: {'PL': 1000, 'Transportation': 200, 'Other expenses': 50},
        transfers: {
          'Feed': -1000,
          'PL': -100,
          'Transportation': -20,
          'Treatments': -30,
          'Other expenses': -5,
        },
      );
      expect(r.costs['Feed'], 9000);
      expect(r.costs['PL'], 900);
      expect(r.costs['Probiotics'], 200);
      expect(r.costs['Nursery treatment adjustment'], -30);
      expect(r.total, 10395);
      expect(r.products('Feed').single.cost, 10000);
    },
  );
  test(
    'unpriced and partial-price activities are explicitly marked and do not invent costs',
    () {
      final r = report([
        feed('2026-10-01', 1, 100, null),
        {...feed('2026-10-01', 2, 50, 5000), 'has_unpriced': true},
      ]);
      expect(r.hasUnpriced, isTrue);
      expect(r.total, 5000);
      expect(r.weeks('Feed').single.days.first.hasUnpriced, isTrue);
      expect(r.weeks('Feed').single.cost, 5000);
    },
  );
  test(
    'mixed treatment units remain separate rather than adding kg to litres',
    () {
      final r = report([
        {
          'activity_date': '2026-10-01',
          'name': 'Product A',
          'source': 'Treatment',
          'category': 'Chemicals',
          'quantity': 2,
          'unit': 'kg',
          'cost': 200,
        },
        {
          'activity_date': '2026-10-01',
          'name': 'Product B',
          'source': 'Treatment',
          'category': 'Chemicals',
          'quantity': 1,
          'unit': 'L',
          'cost': 100,
        },
      ]);
      final day = r.weeks('Chemicals').single.days.first;
      expect(day.quantity, '2 kg\n1 L');
      expect(day.cost, 300);
      expect(day.productNames, 'Product A\nProduct B');
    },
  );
  test(
    'uncategorised external treatment is Other, with unknown quantity preserved',
    () {
      final r = report([
        {
          'activity_date': '2026-10-01',
          'name': 'External mix',
          'source': 'Treatment',
          'quantity': null,
          'unit': null,
          'cost': 50,
        },
      ]);
      expect(r.products('Other').single.quantity, '—');
      expect(r.productCost('Other'), 50);
    },
  );
  test(
    'report endpoint is crop-specific and uses no direct financial table reads',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/get_store_crop_report');
          expect(jsonDecode(request.body), {'p_crop': 'closed-crop'});
          return http.Response(
            jsonEncode(report([]).data),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final r = await InventoryRepository(
        demo: false,
        client: client,
      ).cropReport('closed-crop');
      expect(r.pondName, 'Pond One');
    },
  );
  for (final width in [360.0, 390.0]) {
    testWidgets(
      'Pond Usage expense summary and daily weekly tables fit $width phone',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final r = report(
          [
            feed('2026-10-01', 1, 50, 4800),
            feed('2026-10-01', 2, 50, 5250),
            feed('2026-10-08', 2, 100, 10500),
          ],
          expenses: {'PL': 1000, 'Transportation': 200},
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AquaTheme.light,
            home: StorePondUsageView(
              crop: {'pond_name': 'Pond One', 'stocking_date': '2026-10-01'},
              report: AsyncData(r),
              onRetry: () {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pond One'), findsOneWidget);
        expect(find.text('Culture Start Date: 1 Oct 2026'), findsOneWidget);
        expect(find.text('Total Pond Expense'), findsOneWidget);
        expect(find.text('Total PL Cost:'), findsOneWidget);
        expect(find.textContaining('21,750.00'), findsOneWidget);
        await tester.tap(find.text('Feed').first);
        await tester.pumpAndSettle();
        expect(find.text('Week 1'), findsOneWidget);
        expect(find.text('Avanthi (1 + 2)'), findsOneWidget);
        expect(find.text('Total Weight'), findsOneWidget);
        expect(find.text('Oct 1\nDOC 0'), findsOneWidget);
        expect(find.text('Oct 7\nDOC 6'), findsOneWidget);
        final week2 = find.text('Oct 8\nDOC 7');
        await tester.scrollUntilVisible(
          week2,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(find.text('Oct 8\nDOC 7'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'pond weekly headings are smaller with more space between tables',
    (tester) async {
      tester.view.physicalSize = const Size(390, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: StorePondUsageView(
            crop: {'pond_name': 'Pond One', 'stocking_date': '2026-10-01'},
            report: AsyncData(
              report([
                feed('2026-10-01', 1, 1, 100),
                feed('2026-10-08', 1, 2, 200),
              ]),
            ),
            onRetry: () {},
            onRefresh: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feed').first);
      await tester.pumpAndSettle();
      final date = tester.widget<Text>(find.text('1 Oct 2026 – 7 Oct 2026'));
      expect(date.style!.fontSize, 11);
      expect(
        tester.getTopLeft(find.text('Week 2')).dy -
            tester.getBottomLeft(find.text('Weekly total: ₹100.00')).dy,
        greaterThanOrEqualTo(43),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pond usage tabs swipe and tap together while keeping recorded values',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final r = report([
        feed('2026-10-01', 1, 100, null),
        feed('2026-10-01', 2, 50, 5000),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: StorePondUsageView(
            crop: {'pond_name': 'Pond One', 'stocking_date': '2026-10-01'},
            report: AsyncData(r),
            onRetry: () {},
            onRefresh: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Unpriced activities are excluded from the displayed total.'),
        findsNothing,
      );
      expect(find.text('₹5,000.00'), findsWidgets);
      final title = tester.widget<Text>(find.text('Total Pond Expense'));
      expect(title.style!.fontSize, 13);
      expect(title.style!.color, AquaColors.muted);
      final titleContainer = find.ancestor(
        of: find.text('Total Pond Expense'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).color ==
                  AquaColors.brandSoft,
        ),
      );
      expect(titleContainer, findsOneWidget);
      final tabs = find.byKey(const ValueKey('store-pond-usage-tabs'));
      final pages = find.byKey(const ValueKey('store-pond-usage-pages'));
      final controller = DefaultTabController.of(tester.element(tabs));
      expect(controller.index, 0);
      await tester.drag(pages, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(controller.index, 1);
      expect(find.text('Feed Usage'), findsOneWidget);
      expect(find.text('Week 1'), findsOneWidget);
      await tester.drag(pages, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(controller.index, 2);
      expect(
        find.text('No probiotics usage recorded in this culture.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('All').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('All').first);
      await tester.pumpAndSettle();
      expect(controller.index, 0);
      expect(find.text('Total Pond Expense'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (width, scale) in [(320.0, 1.5), (390.0, 2.0)]) {
    testWidgets('pond usage remains swipeable at $width and $scale text', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: StorePondUsageView(
            crop: {'pond_name': 'Pond One', 'stocking_date': '2026-10-01'},
            report: AsyncData(report([feed('2026-10-01', 1, 50, 4800)])),
            onRetry: () {},
            onRefresh: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Total Pond Expense'), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('store-pond-usage-pages')),
        Offset(-width * .8, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Feed Usage'), findsOneWidget);
      expect(find.text('Week 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('empty category shows guidance and report failure offers retry', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        home: StorePondUsageView(
          crop: {'pond_name': 'Pond One', 'stocking_date': '2026-10-01'},
          report: AsyncData(report([])),
          onRetry: () {},
          onRefresh: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Probiotics'));
    await tester.tap(find.text('Probiotics'));
    await tester.pumpAndSettle();
    expect(
      find.text('No probiotics usage recorded in this culture.'),
      findsOneWidget,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        home: StorePondUsageView(
          crop: {'pond_name': 'Pond One', 'stocking_date': '2026-10-01'},
          report: AsyncError(Exception('offline'), StackTrace.empty),
          onRetry: () {
            retries++;
          },
          onRefresh: () async {},
          errorMessage: 'Try again',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });
  if (Platform.environment['BLUETRACE_CAPTURE_STORE_POND'] == '1') {
    testWidgets('capture swipeable pond usage', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans');
        for (final path in [
          '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
          '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
        ]) {
          font.addFont(
            Future.value(ByteData.sublistView(await File(path).readAsBytes())),
          );
        }
        await font.load();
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
      final r = report(
        [
          feed('2026-10-01', 1, 50, 4800),
          feed('2026-10-01', 2, 50, 5250),
          feed('2026-10-08', 2, 100, 10500),
        ],
        expenses: {'PL': 1000, 'Transportation': 200},
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            theme: AquaTheme.light,
            debugShowCheckedModeBanner: false,
            home: StorePondUsageView(
              crop: {'pond_name': 'Pond One', 'stocking_date': '2026-10-01'},
              report: AsyncData(r),
              onRetry: () {},
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture(String name) async {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        void repaint(RenderObject node) {
          node.markNeedsPaint();
          node.visitChildren(repaint);
        }

        repaint(render);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('../../preview/store-pond-swipe')
            ..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await capture('all');
      await tester.drag(
        find.byKey(const ValueKey('store-pond-usage-pages')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      await capture('feed');
      expect(find.text('Feed Usage'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
