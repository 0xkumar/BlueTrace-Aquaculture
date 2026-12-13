import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/features/farmer/nursery_shifting_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _day(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

void main() {
  final started = DateUtils.dateOnly(
    DateTime.now().subtract(const Duration(days: 10)),
  );
  final pond = <String, dynamic>{
    'id': 'nursery',
    'name': 'Nursery A',
    'farm_id': 'farm',
    'status': 'ACTIVE',
    'stocking_date': _day(started),
    'current_crop_id': 'current',
    'purchased_pl': 100000,
    'bonus_pl': 0,
  };

  Map<String, dynamic> transfer(
    String id, {
    bool incoming = false,
    String? crop = 'current',
    DateTime? day,
    DateTime? origin,
  }) => {
    'id': id,
    'source_pond_id': incoming ? 'other' : 'nursery',
    'destination_pond_id': incoming ? 'nursery' : 'other',
    (incoming ? 'destination_crop_id' : 'source_crop_id'): ?crop,
    'source_name_snapshot': incoming ? 'Other nursery' : 'Nursery A',
    'destination_name_snapshot': incoming ? 'Nursery A' : id,
    'shift_date': _day(day ?? started.add(const Duration(days: 2))),
    'created_at': (day ?? started.add(const Duration(days: 2)))
        .toUtc()
        .toIso8601String(),
    'pl_shifted': 1000,
    if (origin != null) 'crop_started_on': _day(origin),
  };

  void seed(List<Map<String, dynamic>> transfers, {bool closed = false}) {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode({...pond, if (closed) 'status': 'CLOSED'}),
      ],
      NurseryShiftingRepository.demoKey: transfers.map(jsonEncode).toList(),
    });
  }

  test(
    'running-cycle list includes both directions and excludes old crop IDs',
    () async {
      seed([
        transfer('current-out'),
        transfer('current-in', incoming: true),
        // These share a current-cycle date: crop identity still wins.
        transfer('previous-out', crop: 'previous'),
        transfer('previous-in', incoming: true, crop: 'previous'),
      ]);
      final repo = NurseryShiftingRepository(demo: true);
      expect(
        (await repo.transfers('nursery')).map((record) => record.id),
        unorderedEquals(['current-out', 'current-in']),
      );
      expect(await repo.history('nursery'), hasLength(4));
    },
  );

  test(
    'legacy rows use physical cycle start and source biological origin',
    () async {
      seed([
        transfer('current-legacy', crop: null),
        transfer(
          'old-date',
          crop: null,
          day: started.subtract(const Duration(days: 1)),
        ),
        transfer(
          'old-origin',
          crop: null,
          origin: started.subtract(const Duration(days: 90)),
        ),
        // Incoming origins belong to their source nursery, not this pond.
        transfer(
          'incoming-legacy',
          incoming: true,
          crop: null,
          origin: started.subtract(const Duration(days: 30)),
        ),
      ]);
      final repo = NurseryShiftingRepository(demo: true);
      expect(
        (await repo.transfers('nursery')).map((record) => record.id),
        unorderedEquals(['current-legacy', 'incoming-legacy']),
      );
      expect(await repo.history('nursery'), hasLength(4));
    },
  );

  test(
    'closed cycles have no entry-page transfers and retain their history',
    () async {
      seed([transfer('previous')], closed: true);
      final repo = NurseryShiftingRepository(demo: true);
      expect(await repo.transfers('nursery'), isEmpty);
      expect(await repo.history('nursery'), hasLength(1));
      expect(await repo.transfers('missing'), isEmpty);
    },
  );

  test('live list filters by the open cycle ID in both directions', () async {
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'key',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(
            request.url.path.endsWith('/pond_crop_cycles')
                ? {'id': 'current'}
                : [],
          ),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final repo = NurseryShiftingRepository(demo: false, client: client);
    expect(await repo.transfers('nursery'), isEmpty);
    final cycleRequest = requests.first;
    expect(cycleRequest.url.queryParameters['pond_id'], 'eq.nursery');
    expect(cycleRequest.url.queryParameters['closed_at'], 'is.null');
    final transferRequest = requests.singleWhere(
      (request) => request.url.path.endsWith('/pond_nursery_transfers'),
    );
    expect(
      transferRequest.url.queryParameters['or'],
      '(source_crop_id.eq.current,destination_crop_id.eq.current)',
    );
    requests.clear();
    await repo.history('nursery');
    expect(
      requests.first.url.queryParameters['or'],
      '(source_pond_id.eq.nursery,destination_pond_id.eq.nursery)',
    );
  });

  test('live list stays empty when there is no open cycle', () async {
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'key',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          'null',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    expect(
      await NurseryShiftingRepository(
        demo: false,
        client: client,
      ).transfers('nursery'),
      isEmpty,
    );
    expect(requests, hasLength(1));
  });

  testWidgets('entry page labels and counts only current-cycle transfers', (
    tester,
  ) async {
    seed([
      transfer('Current destination'),
      transfer('Previous destination', crop: 'previous'),
    ]);
    tester.view.physicalSize = const Size(390, 844);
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
            NurseryShiftingRepository(demo: true),
          ),
        ],
        child: MaterialApp(
          theme: AquaTheme.light,
          home: const NurseryShiftingScreen(pondId: 'nursery'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Current cycle transfers'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1 transfer'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Nursery A to Current destination'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Nursery A to Current destination'), findsOneWidget);
    expect(find.text('Nursery A to Previous destination'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
