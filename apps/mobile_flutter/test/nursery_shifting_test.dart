import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/domain/pond_insights_protocol.dart';
import 'package:aqualedger_mobile/features/farmer/nursery_shifting_screen.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondInsightsProvider;
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _day(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

final _boundary = PondBoundary([
  const LatLng(16.8, 80.6),
  const LatLng(16.8005, 80.6),
  const LatLng(16.8, 80.6005),
]);

Map<String, dynamic> _source(DateTime stocked) => {
  'id': 'source-pond',
  'farm_id': 'farm-1',
  'name': 'Pond A',
  'species': 'VANNAMEI',
  'stocking_date': _day(stocked),
  'purchased_pl': 500000,
  'bonus_pl': 0,
  'status': 'ACTIVE',
  'check_tray_count': 2,
  'boundary_geojson': _boundary.toGeoJson(),
  'area_square_meters': _boundary.areaSquareMeters,
  'location_updated_at': stocked.toIso8601String(),
  'total_pl_price_rupees': 50000,
  'transportation_other_expenses_rupees': 5000,
  'batch_month': '2026-05-01',
  'crop_name': 'Summer Crop 2026',
};

Map<String, dynamic> _target({bool active = false}) => {
  'id': 'existing-pond',
  'farm_id': 'farm-1',
  'name': 'Pond B',
  'species': 'VANNAMEI',
  'stocking_date': _day(DateTime.now().subtract(const Duration(days: 10))),
  'purchased_pl': 200000,
  'bonus_pl': 0,
  'status': active ? 'ACTIVE' : 'CLOSED',
  'closed_at': active
      ? null
      : DateTime.now()
            .subtract(const Duration(days: 2))
            .toUtc()
            .toIso8601String(),
  'check_tray_count': 3,
  'boundary_geojson': _boundary.toGeoJson(),
  'area_square_meters': _boundary.areaSquareMeters,
  'location_updated_at': DateTime.now().toIso8601String(),
};

NurseryShiftRequest _request({
  required DateTime shiftDate,
  String? existingId,
  String newName = 'Pond C',
  int shiftedPl = 100000,
}) => NurseryShiftRequest(
  requestId: 'dce50000-0000-4000-8000-000000000001',
  sourcePondId: 'source-pond',
  destinationPondId: existingId,
  newPondName: existingId == null ? newName : null,
  newTrayCount: existingId == null ? 2 : null,
  newBoundary: existingId == null ? _boundary : null,
  shiftDate: shiftDate,
  shiftedPl: shiftedPl,
);

class _CountingNurseryRepository extends NurseryShiftingRepository {
  _CountingNurseryRepository() : super(demo: true);
  int saves = 0;
  NurseryShiftRequest? lastPreview;

  @override
  Future<NurseryShiftPreview> preview(NurseryShiftRequest request) async {
    lastPreview = request;
    return super.preview(request);
  }

  @override
  Future<String> saveShift(NurseryShiftRequest request) async {
    saves++;
    return super.saveShift(request);
  }
}

class _LostReplyNurseryRepository extends _CountingNurseryRepository {
  _LostReplyNurseryRepository(this.failure);
  final Object failure;
  int previews = 0;
  @override
  Future<NurseryShiftPreview> preview(NurseryShiftRequest request) {
    previews++;
    return super.preview(request);
  }

  @override
  Future<String> saveShift(NurseryShiftRequest request) async {
    final destination = await super.saveShift(request);
    if (saves == 1) throw failure;
    return destination;
  }
}

Future<void> _pumpNursery(
  WidgetTester tester, {
  NurseryShiftingRepository? repository,
  double width = 390,
  double scale = 1,
  Future<PondInsightsData> Function()? insights,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(
    QuickInputRepository.pondsKey,
    prefs.getStringList(QuickInputRepository.pondsKey)!.map((encoded) {
      final row = jsonDecode(encoded) as Map<String, dynamic>;
      row.putIfAbsent(
        'location_updated_at',
        () => DateTime.now().toIso8601String(),
      );
      return jsonEncode(row);
    }).toList(),
  );
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        quickPondsProvider.overrideWith(
          (ref) => QuickInputRepository(demo: true).ponds(),
        ),
        nurseryShiftingRepositoryProvider.overrideWithValue(
          repository ?? NurseryShiftingRepository(demo: true),
        ),
        if (insights != null)
          pondInsightsProvider('source-pond').overrideWith((ref) => insights()),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const NurseryShiftingScreen(pondId: 'source-pond'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _selectExisting(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('shift-existing-pond')));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('Pond B').last);
  await tester.pumpAndSettle();
}

Future<void> _enterShiftSize(
  WidgetTester tester, {
  String size = '1',
  String weight = '100',
  bool count = false,
}) async {
  final sizeField = find.byKey(const ValueKey('shift-shrimp-size'));
  await tester.ensureVisible(sizeField);
  await tester.enterText(sizeField, size);
  if (count) {
    await tester.tap(find.byKey(const ValueKey('shift-size-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('count').last);
    await tester.pumpAndSettle();
  }
  final weightField = find.byKey(const ValueKey('shift-total-weight'));
  await tester.ensureVisible(weightField);
  await tester.enterText(weightField, weight);
  await tester.pumpAndSettle();
}

void main() {
  final stocked = DateUtils.dateOnly(
    DateTime.now().subtract(const Duration(days: 25)),
  );
  final shiftDate = DateUtils.dateOnly(
    DateTime.now().subtract(const Duration(days: 1)),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(_source(stocked)),
        jsonEncode(_target()),
      ],
      QuickInputRepository.feedKey: [
        jsonEncode({
          'pond_id': 'source-pond',
          'feed_date': _day(shiftDate),
          'quantity_kg': 100,
          'inventory_product_id': 'store-feed',
          'cost_snapshot': 10000,
        }),
      ],
    });
  });

  test('preview uses 20% of original stocking and continues DOC', () async {
    final preview = await NurseryShiftingRepository(
      demo: true,
    ).preview(_request(shiftDate: shiftDate));
    expect(preview.sharePercent, 20);
    expect(preview.sourceRemainingBefore, 500000);
    expect(preview.sourceRemainingAfter, 400000);
    expect(preview.inheritedFeedKg, 20);
    expect(preview.inheritedFeedCostRupees, 2000);
    expect(preview.inheritedPlCostRupees, 10000);
    expect(preview.inheritedTransportCostRupees, 1000);
    expect(preview.docOnShiftDate, 24);
    expect(preview.docNextDay, 25);
  });

  test(
    'preview only subtracts transfers belonging to the current source crop',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(_source(stocked)..['current_crop_id'] = 'current-crop'),
      ]);
      await prefs.setStringList(NurseryShiftingRepository.demoKey, [
        jsonEncode({
          'source_pond_id': 'source-pond',
          'source_crop_id': 'previous-crop',
          'shift_date': _day(stocked.add(const Duration(days: 1))),
          'pl_shifted': 250000,
        }),
        jsonEncode({
          'source_pond_id': 'source-pond',
          'source_crop_id': 'source-pond',
          'crop_started_on': _day(stocked.subtract(const Duration(days: 40))),
          'shift_date': _day(stocked.add(const Duration(days: 1))),
          'pl_shifted': 150000,
        }),
        jsonEncode({
          'source_pond_id': 'source-pond',
          'source_crop_id': 'current-crop',
          'shift_date': _day(shiftDate.subtract(const Duration(days: 1))),
          'pl_shifted': 100000,
        }),
      ]);
      final preview = await NurseryShiftingRepository(
        demo: true,
      ).preview(_request(shiftDate: shiftDate));
      expect(preview.originalStockedPl, 500000);
      expect(preview.sourceRemainingBefore, 400000);
      expect(preview.sourceRemainingAfter, 300000);
    },
  );

  test('new pond shift links both ponds and a retry is idempotent', () async {
    final repo = NurseryShiftingRepository(demo: true);
    final request = _request(shiftDate: shiftDate);
    final destinationId = await repo.saveShift(request);
    expect(await repo.saveShift(request), destinationId);
    final ponds = await QuickInputRepository(demo: true).ponds();
    final created = ponds.singleWhere((pond) => pond.id == destinationId);
    expect(created.data['batch_month'], '2026-05-01');
    expect(created.data['crop_name'], 'Summer Crop 2026');
    expect(
      (await PondOverviewRepository(
        demo: true,
      ).cycles(destinationId)).single.cropName,
      'Summer Crop 2026',
    );
    expect(created.name, 'Pond C');
    expect(created.trayCount, 2);
    expect(created.stockingDate, shiftDate);
    expect(created.cultureOriginDate, stocked);
    expect(created.firstRecordDate, shiftDate);
    expect(created.data['nursery_effective_date'], _day(shiftDate));
    expect(created.data['current_crop_id'], destinationId);
    expect(
      (await repo.history('source-pond')).single.destinationPondId,
      destinationId,
    );
    expect((await repo.history(destinationId)).single.sourcePondName, 'Pond A');
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList(QuickInputRepository.feedKey),
      hasLength(1),
      reason: 'Original source feed records remain intact.',
    );
    final transfer =
        jsonDecode(
              prefs.getStringList(NurseryShiftingRepository.demoKey)!.single,
            )
            as Map<String, dynamic>;
    expect(transfer['inherited_feed_kg'], 20);
    expect(transfer['feed_cost_rupees'], 2000);
    expect(transfer['pl_cost_rupees'], 10000);
    expect(transfer['source_original_stocked_pl'], 500000);
    expect(transfer['source_remaining_pl_before'], 500000);
    final insights = DemoAppRepository();
    final sourceInsights = await insights.pondInsights('source-pond');
    expect(sourceInsights.totalStockedPl, 500000);
    expect(sourceInsights.availablePl, 400000);
    expect(sourceInsights.shiftedPl, 100000);
    final destinationInsights = await insights.pondInsights(destinationId);
    expect(destinationInsights.totalStockedPl, 100000);
    expect(destinationInsights.availablePl, 100000);
    expect(
      destinationInsights.averageBodyWeightG,
      PondInsightsProtocol.weightByDensity(
        density: 95000 / _boundary.areaSquareMeters,
        doc: 25,
      ),
    );
    expect(
      destinationInsights.totalFeedKg,
      20,
      reason:
          'Inherited feed belongs to the destination crop total; daily records remain unchanged.',
    );
    expect(destinationInsights.totalFeedComplete, isTrue);
  });

  test('new shifted pond cannot duplicate an existing physical pond', () async {
    final repo = NurseryShiftingRepository(demo: true);
    final prefs = await SharedPreferences.getInstance();
    final request = _request(shiftDate: shiftDate, newName: ' pond b ');
    for (final active in [false, true]) {
      final original = [
        jsonEncode(_source(stocked)),
        jsonEncode(_target(active: active)),
      ];
      await prefs.setStringList(QuickInputRepository.pondsKey, original);
      await expectLater(repo.preview(request), throwsFormatException);
      await expectLater(repo.saveShift(request), throwsFormatException);
      expect(prefs.getStringList(QuickInputRepository.pondsKey), original);
    }
    final unique = _request(shiftDate: shiftDate, newName: 'New pond');
    final destinationId = await repo.saveShift(unique);
    final ponds = await QuickInputRepository(demo: true).ponds();
    expect(ponds, hasLength(3));
    expect(ponds.singleWhere((p) => p.id == destinationId).name, 'New pond');
  });

  test(
    'existing active target needs manual close; closed target is reused',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(_source(stocked)),
        jsonEncode(_target(active: true)),
      ]);
      final repo = NurseryShiftingRepository(demo: true);
      final request = _request(
        shiftDate: shiftDate,
        existingId: 'existing-pond',
      );
      expect((await repo.preview(request)).destinationNeedsClose, isTrue);
      await expectLater(repo.saveShift(request), throwsFormatException);

      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(_source(stocked)),
        jsonEncode(_target()),
      ]);
      expect((await repo.preview(request)).destinationNeedsClose, isFalse);
      final destinationId = await repo.saveShift(request);
      final ponds = await QuickInputRepository(demo: true).ponds();
      final replacement = ponds.singleWhere((pond) => pond.id == destinationId);
      expect(destinationId, 'existing-pond');
      expect(ponds, hasLength(2));
      expect(replacement.name, 'Pond B');
      expect(replacement.trayCount, 3);
      expect(replacement.active, isTrue);
    },
  );

  test(
    'prevents emptying the source and shifting before effective date',
    () async {
      final repo = NurseryShiftingRepository(demo: true);
      await expectLater(
        repo.preview(_request(shiftDate: shiftDate, shiftedPl: 500000)),
        throwsFormatException,
      );
      await expectLater(
        repo.preview(
          _request(shiftDate: stocked.subtract(const Duration(days: 1))),
        ),
        throwsFormatException,
      );
    },
  );

  test('live preview and save call the contracted RPCs', () async {
    final calls = <String, Map<String, dynamic>>{};
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        final name = request.url.pathSegments.last;
        calls[name] = Map<String, dynamic>.from(
          jsonDecode(request.body) as Map,
        );
        if (name == 'preview_nursery_shift') {
          return http.Response(
            jsonEncode({
              'share_percent': 20,
              'source_original_stocked_pl': 500000,
              'source_remaining_pl_before': 500000,
              'source_remaining_pl_after': 400000,
              'inherited_feed_kg': 20,
              'inherited_feed_cost_rupees': 2000,
              'inherited_pl_cost_rupees': 10000,
              'inherited_transport_cost_rupees': 1000,
              'inherited_application_cost_rupees': 0,
              'inherited_other_cost_rupees': 0,
              'doc_on_shift_date': 25,
              'doc_next_day': 26,
              'destination_needs_close': false,
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (name == 'shift_nursery_crop') {
          return http.Response(
            '"destination-pond"',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response('{}', 404, request: request);
      }),
    );
    addTearDown(client.dispose);
    final repo = NurseryShiftingRepository(demo: false, client: client);
    final request = _request(shiftDate: shiftDate);
    expect((await repo.preview(request)).sharePercent, 20);
    expect(await repo.saveShift(request), 'destination-pond');
    expect(calls['preview_nursery_shift']?['p_shifted_pl'], 100000);
    expect(calls['shift_nursery_crop']?['p_request_id'], request.requestId);
    expect(
      calls['shift_nursery_crop']?['p_new_pond']?['boundary_geojson']?['type'],
      'Polygon',
    );
  });

  testWidgets('form uses existing ponds with no new pond controls', (
    tester,
  ) async {
    await _pumpNursery(tester);
    expect(find.byKey(const ValueKey('shift-existing-pond')), findsOneWidget);
    expect(find.byKey(const ValueKey('shift-existing')), findsNothing);
    expect(find.byKey(const ValueKey('shift-create-new')), findsNothing);
    expect(find.byKey(const ValueKey('shift-new-name')), findsNothing);
    expect(find.byKey(const ValueKey('shift-trays')), findsNothing);
    expect(find.byKey(const ValueKey('shift-location')), findsNothing);
    expect(find.byKey(const ValueKey('shift-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('shift-shrimp-size')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('shift-total-weight')),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('shift-total-weight')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('running ponds are visible but disabled in destination menu', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(QuickInputRepository.pondsKey, [
      jsonEncode(_source(stocked)),
      jsonEncode(_target(active: true)),
      jsonEncode({..._target(), 'id': 'closed-pond', 'name': 'Pond C'}),
    ]);
    await _pumpNursery(tester);
    final dropdown = tester.widget<AquaDropdownFormField<String>>(
      find.byKey(const ValueKey('shift-existing-pond')),
    );
    final items = dropdown.items;
    expect(items.map((item) => item.value), ['closed-pond', 'existing-pond']);
    expect(
      items.singleWhere((item) => item.value == 'existing-pond').enabled,
      isFalse,
    );
    expect(
      items.singleWhere((item) => item.value == 'closed-pond').enabled,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('shift-existing-pond')));
    await tester.pumpAndSettle();
    expect(find.text('Running cycle · unavailable'), findsWidgets);
    expect(
      tester
          .widget<Text>(find.text('Running cycle · unavailable').last)
          .style!
          .color,
      const Color(0xFFA3ADB0),
    );
    expect(
      tester.widget<Text>(find.text('Pond B').last).style!.color,
      const Color(0xFFA3ADB0),
    );
    await tester.tap(find.text('Pond B').last);
    await tester.pumpAndSettle();
    expect(find.text('Review nursery shift'), findsNothing);
    await tester.tap(find.text('Pond C').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .state<FormFieldState<String>>(
            find.byKey(const ValueKey('shift-existing-pond')),
          )
          .value,
      'closed-pond',
    );
    expect(
      find.text(
        'Review the feed and costs carried with the shrimp before confirming.',
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('closed prior rows of running physical ponds are disabled', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(QuickInputRepository.pondsKey, [
      jsonEncode(_source(stocked)),
      jsonEncode(_target()),
      jsonEncode({
        ..._target(active: true),
        'id': 'running-successor',
        'name': ' pond b ',
      }),
      jsonEncode({..._target(), 'id': 'closed-pond', 'name': 'Pond C'}),
      jsonEncode({..._target(), 'id': 'older-source', 'name': 'Pond A'}),
    ]);
    await _pumpNursery(tester);
    final items = tester
        .widget<AquaDropdownFormField<String>>(
          find.byKey(const ValueKey('shift-existing-pond')),
        )
        .items;
    for (final id in ['existing-pond', 'running-successor', 'older-source']) {
      expect(items.singleWhere((item) => item.value == id).enabled, isFalse);
    }
    expect(
      items.singleWhere((item) => item.value == 'closed-pond').enabled,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('last destination selection reopens below the pond field', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(QuickInputRepository.pondsKey, [
      jsonEncode(_source(stocked)),
      for (var number = 1; number <= 12; number++)
        jsonEncode({
          ..._target(),
          'id': 'destination-$number',
          'name': 'Destination $number',
        }),
    ]);
    await _pumpNursery(tester);
    final field = find.byKey(const ValueKey('shift-existing-pond'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    final originalTop = tester.getTopLeft(find.text('Destination 1').last).dy;
    await tester.ensureVisible(find.text('Destination 12').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Destination 12').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<AquaDropdownFormField<String>>(field).initialValue,
      'destination-12',
    );
    await tester.tap(field);
    await tester.pumpAndSettle();
    final reopenedTop = tester.getTopLeft(find.text('Destination 1').last).dy;
    expect(reopenedTop, closeTo(originalTop, 1));
    expect(reopenedTop, greaterThan(tester.getBottomRight(field).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a selected pond becoming unavailable disables transfer review', (
    tester,
  ) async {
    final repo = _CountingNurseryRepository();
    await _pumpNursery(tester, repository: repo);
    await _selectExisting(tester);
    await _enterShiftSize(tester);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('review-nursery-shift')),
          )
          .onPressed,
      isNotNull,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(QuickInputRepository.pondsKey, [
      jsonEncode(_source(stocked)),
      jsonEncode(_target()),
      jsonEncode({..._target(active: true), 'id': 'running-successor'}),
    ]);
    ProviderScope.containerOf(
      tester.element(find.byType(NurseryShiftingScreen)),
    ).invalidate(quickPondsProvider);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('review-nursery-shift')),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('A new cycle will start in Pond B.'), findsNothing);
    expect(repo.lastPreview, isNull);
    expect(repo.saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'same-named closed destination ponds show distinct culture dates',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(_source(stocked)),
        jsonEncode(_target()),
        jsonEncode({
          ..._target(),
          'id': 'older-pond',
          'stocking_date': _day(stocked.subtract(const Duration(days: 50))),
          'closed_at': shiftDate
              .subtract(const Duration(days: 7))
              .toUtc()
              .toIso8601String(),
        }),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            quickPondsProvider.overrideWith(
              (ref) => QuickInputRepository(demo: true).ponds(),
            ),
          ],
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const NurseryShiftingScreen(pondId: 'source-pond'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shift-existing-pond')));
      await tester.pumpAndSettle();
      final labels = find
          .textContaining('Closed ·')
          .evaluate()
          .map((element) {
            return (element.widget as Text).data;
          })
          .whereType<String>()
          .toSet();
      expect(labels, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('review popup explains share, costs and same-day feeding', (
    tester,
  ) async {
    final repo = NurseryShiftingRepository(demo: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quickPondsProvider.overrideWith(
            (ref) => QuickInputRepository(demo: true).ponds(),
          ),
          nurseryShiftingRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const NurseryShiftingScreen(pondId: 'source-pond'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('shift-existing-pond')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Pond B').last);
    await tester.pumpAndSettle();
    await _enterShiftSize(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('review-nursery-shift')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
    await tester.pumpAndSettle();
    expect(find.text('Review nursery shift'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Original feed records stay visible'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Destination feed can be recorded on'),
      findsOneWidget,
    );
    expect(find.textContaining('The next day is DOC'), findsOneWidget);
    expect(
      find.textContaining('Original feed records stay visible'),
      findsOneWidget,
    );
    expect(await repo.history('source-pond'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('source card uses remaining PL after earlier transfers', (
    tester,
  ) async {
    final repo = NurseryShiftingRepository(demo: true);
    await repo.saveShift(_request(shiftDate: shiftDate));
    await _pumpNursery(tester, repository: repo);
    expect(find.text('4,00,000 PL available'), findsOneWidget);
    expect(find.text('5,00,000 PL available'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Pond A to Pond C'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Pond A to Pond C'), findsOneWidget);
    expect(find.textContaining('1,00,000 shrimp shifted'), findsOneWidget);
    expect(find.text('1 transfer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unknown source balance never shows original stocking as available',
    (tester) async {
      final pending = Completer<PondInsightsData>();
      await _pumpNursery(tester, insights: () => pending.future);
      expect(find.text('Checking available PL…'), findsOneWidget);
      expect(find.text('5,00,000 PL available'), findsNothing);
      pending.completeError(StateError('Unavailable'));
      await tester.pumpAndSettle();
      expect(
        find.text('Available PL will be checked during review'),
        findsOneWidget,
      );
      expect(find.text('5,00,000 PL available'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('required quantity error stays visible above the review action', (
    tester,
  ) async {
    final repo = _CountingNurseryRepository();
    await _pumpNursery(tester, repository: repo, width: 360, scale: 1.5);
    await _selectExisting(tester);
    await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
    await tester.pumpAndSettle();
    final message = find.text(
      'Enter a valid shrimp size in grams or count/kg.',
    );
    expect(message, findsOneWidget);
    expect(
      tester.getBottomRight(message).dy,
      lessThan(
        tester
            .getTopLeft(find.byKey(const ValueKey('review-nursery-shift')))
            .dy,
      ),
    );
    expect(repo.saves, 0);
    expect(await repo.history('source-pond'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('grams and count/kg calculate the same shrimp total', (
    tester,
  ) async {
    await _pumpNursery(tester);
    await _selectExisting(tester);
    await _enterShiftSize(tester, size: '2.5', weight: '250');
    await tester.ensureVisible(
      find.byKey(const ValueKey('shift-calculated-shrimp')),
    );
    expect(find.text('1,00,000 shrimp'), findsOneWidget);
    await _enterShiftSize(tester, size: '400', weight: '250', count: true);
    await tester.ensureVisible(
      find.byKey(const ValueKey('shift-calculated-shrimp')),
    );
    expect(find.text('1,00,000 shrimp'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (size, weight, count, expected) in [
    ('100', '0.145', true, 15),
    ('0.4', '1.001', false, 2503),
  ]) {
    testWidgets(
      'decimal half totals are rounded exactly before review: $expected',
      (tester) async {
        final repo = _CountingNurseryRepository();
        await _pumpNursery(tester, repository: repo);
        await _selectExisting(tester);
        await _enterShiftSize(tester, size: size, weight: weight, count: count);
        await tester.ensureVisible(
          find.byKey(const ValueKey('shift-calculated-shrimp')),
        );
        expect(
          find.text(
            '${NumberFormat.decimalPattern('en_IN').format(expected)} shrimp',
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
        await tester.pumpAndSettle();
        expect(repo.lastPreview!.shiftedPl, expected);
        expect(repo.saves, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('rounded calculated shrimp and entered weight are reviewed', (
    tester,
  ) async {
    final repo = _CountingNurseryRepository();
    await _pumpNursery(tester, repository: repo);
    await _selectExisting(tester);
    await _enterShiftSize(tester, size: '3', weight: '100');
    await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
    await tester.pumpAndSettle();
    expect(repo.lastPreview!.shiftedPl, 33333);
    expect(repo.lastPreview!.shiftedWeightKg, 100);
    expect(repo.lastPreview!.shrimpSizeValue, 3);
    expect(repo.lastPreview!.shrimpSizeUnit, 'g');
    expect(find.text('33,333'), findsOneWidget);
    expect(find.text('3 g/shrimp'), findsOneWidget);
    expect(find.text('100 kg'), findsOneWidget);
    expect(repo.saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rounded-zero transfer percentage shows the requested message', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final ponds = prefs
        .getStringList(QuickInputRepository.pondsKey)!
        .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
        .toList();
    ponds.firstWhere((row) => row['id'] == 'source-pond')['purchased_pl'] =
        1000000000;
    await prefs.setStringList(
      QuickInputRepository.pondsKey,
      ponds.map(jsonEncode).toList(),
    );
    final repo = _CountingNurseryRepository();
    await _pumpNursery(tester, repository: repo);
    await _selectExisting(tester);
    await _enterShiftSize(tester, size: '1', weight: '0.001');
    await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
    await tester.pumpAndSettle();
    expect(find.text('Transfer Quantity is Too small'), findsOneWidget);
    expect(repo.saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('zero and nonfinite weight cannot reach preview or save', (
    tester,
  ) async {
    final repo = _CountingNurseryRepository();
    await _pumpNursery(tester, repository: repo);
    await _selectExisting(tester);
    for (final weight in ['0', 'NaN', 'Infinity', '-2']) {
      await _enterShiftSize(tester, size: '2', weight: weight);
      await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the total shrimp weight in kg.'), findsOneWidget);
      expect(repo.lastPreview, isNull);
      expect(repo.saves, 0);
    }
    expect(tester.takeException(), isNull);
  });

  for (final failure in [
    StateError('Response lost after commit'),
    const PostgrestException(message: 'Bad gateway', code: '502'),
  ]) {
    testWidgets(
      'lost ${failure.runtimeType} response retries before fresh preview',
      (tester) async {
        final repo = _LostReplyNurseryRepository(failure);
        await _pumpNursery(tester, repository: repo);
        await _selectExisting(tester);
        await _enterShiftSize(tester, size: '2.5', weight: '750');
        await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('confirm-nursery-shift')),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.byKey(const ValueKey('confirm-nursery-shift')));
        await tester.pumpAndSettle();
        expect(repo.saves, 1);
        expect(
          tester
              .widget<TextField>(
                find.byKey(const ValueKey('shift-total-weight')),
              )
              .enabled,
          isFalse,
        );
        expect(find.text('Retry transfer'), findsOneWidget);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NurseryShiftingScreen)),
        );
        container.invalidate(quickPondsProvider);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
        await tester.pumpAndSettle();
        expect(repo.previews, 1);
        expect(repo.saves, 2);
        expect(await repo.history('source-pond'), hasLength(1));
        expect(
          find.text('Shrimp shifted to the destination pond'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('existing pond transfer saves only after reviewed confirmation', (
    tester,
  ) async {
    final repo = _CountingNurseryRepository();
    await _pumpNursery(tester, repository: repo);
    await _selectExisting(tester);
    await _enterShiftSize(tester);
    await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
    await tester.pumpAndSettle();
    expect(repo.saves, 0);
    expect(find.text('Available before this shift'), findsOneWidget);
    for (final label in [
      'Feed cost',
      'PL cost',
      'Transport cost',
      'Treatment cost',
      'Other costs',
      'Total cost carried',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('confirm-nursery-shift')));
    await tester.pumpAndSettle();
    expect(repo.saves, 1);
    final records = await repo.history('source-pond');
    expect(records, hasLength(1));
    final destination = (await QuickInputRepository(
      demo: true,
    ).ponds()).singleWhere((pond) => pond.name == 'Pond B' && pond.active);
    expect(records.single.destinationPondId, destination.id);
    expect(destination.trayCount, 3);
    expect(find.text('Shrimp shifted to the destination pond'), findsOneWidget);
    expect(find.textContaining('1,00,000 shrimp shifted'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('shift-shrimp-size')))
          .controller!
          .text,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact nursery form fits narrow large text and keeps review above keyboard',
    (tester) async {
      await _pumpNursery(tester, width: 360, scale: 1.5);
      await _selectExisting(tester);
      await _enterShiftSize(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final review = find.byKey(const ValueKey('review-nursery-shift'));
      expect(tester.getBottomRight(review).dy, lessThanOrEqualTo(844 - 300));
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Review nursery shift'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton).last);
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shift-create-new')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selecting a shifting date releases the completed quantity input',
    (tester) async {
      await _pumpNursery(tester);
      await _selectExisting(tester);
      final quantity = find.byKey(const ValueKey('shift-shrimp-size'));
      await tester.ensureVisible(quantity);
      await tester.tap(quantity);
      await tester.enterText(quantity, '1');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('shift-date')));
      await tester.tap(find.byKey(const ValueKey('shift-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .focusNode
            .hasFocus,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('reports missing live migration without claiming a save', () async {
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient(
        (request) async => http.Response(
          '{"code":"PGRST202","message":"Function not found"}',
          404,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );
    addTearDown(client.dispose);
    await expectLater(
      NurseryShiftingRepository(
        demo: false,
        client: client,
      ).preview(_request(shiftDate: shiftDate)),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('database is updated'),
        ),
      ),
    );
  });
}
