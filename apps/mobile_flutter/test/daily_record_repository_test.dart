import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/core/data/daily_record_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _now = DateTime.utc(2026, 10, 27, 3);
const _pond = QuickPond({
  'id': 'pond',
  'name': 'Current pond',
  'farm_id': 'farm',
  'status': 'ACTIVE',
  'stocking_date': '2026-10-01',
  'current_crop_id': 'current',
  'purchased_pl': 10000,
  'bonus_pl': 0,
});

const _dates = {
  DailyRecordKind.feed: 'feed_date',
  DailyRecordKind.treatment: 'treatment_date',
  DailyRecordKind.tray: 'feeding_date',
  DailyRecordKind.sampling: 'sample_date',
  DailyRecordKind.harvest: 'harvest_date',
  DailyRecordKind.water: 'report_date',
  DailyRecordKind.microbiology: 'report_date',
};
const _storage = {
  DailyRecordKind.feed: 'aqualedger.demo.feed.v1',
  DailyRecordKind.treatment: 'aqualedger.demo.applications.v1',
  DailyRecordKind.tray: 'aqualedger.demo.pond_tray_checks.v1',
  DailyRecordKind.sampling: 'aqualedger.demo.counts.v1',
  DailyRecordKind.harvest: 'aqualedger.demo.pond_harvest_records.v1',
  DailyRecordKind.water: 'aqualedger.demo.pond_water_reports.v1',
  DailyRecordKind.microbiology: 'aqualedger.demo.pond_vibrio_reports.v1',
};
const _sections = {
  DailyRecordKind.feed: 'feeds',
  DailyRecordKind.treatment: 'applications',
  DailyRecordKind.tray: 'trays',
  DailyRecordKind.sampling: 'counts',
  DailyRecordKind.harvest: 'harvests',
  DailyRecordKind.water: 'water_reports',
  DailyRecordKind.microbiology: 'microbiology_reports',
};

Map<String, dynamic> _row(
  DailyRecordKind kind,
  String id,
  String day, [
  Map<String, dynamic> extra = const {},
]) => {
  'id': id,
  'pond_id': 'pond',
  'crop_id': 'current',
  _dates[kind]!: day,
  'created_at': '2026-10-27T02:00:00Z',
  ...extra,
};

void _seed(
  Map<DailyRecordKind, List<Map<String, dynamic>>> kinds, {
  List<String> deleted = const [],
  List<Map<String, dynamic>> cycles = const [],
}) => SharedPreferences.setMockInitialValues({
  for (final kind in kinds.keys)
    _storage[kind]!: kinds[kind]!.map(jsonEncode).toList(),
  'aqualedger.demo.deleted-pond-records.v1': deleted,
  QuickInputRepository.cyclesKey: cycles.map(jsonEncode).toList(),
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'local pond/date records remain readable without a current cycle ID',
    () async {
      final data = {..._pond.data}..remove('current_crop_id');
      _seed({
        DailyRecordKind.sampling: [
          _row(DailyRecordKind.sampling, 'saved-sample', '2026-10-15', {
            'crop_id': 'pond:2026-10-01',
          }),
          _row(DailyRecordKind.sampling, 'previous-cycle', '2026-10-15', {
            'crop_id': 'pond:2026-09-01',
          }),
        ],
      });
      final repository = DailyRecordRepository(demo: true, now: () => _now);
      final rows = await repository.recordsForDate(
        QuickPond(data),
        DailyRecordKind.sampling,
        DateTime(2026, 10, 15),
      );
      expect(rows.map((row) => row['id']), ['saved-sample']);
      expect(
        await repository.recordsForDate(
          _pond,
          DailyRecordKind.sampling,
          DateTime(2026, 10, 15),
        ),
        isEmpty,
        reason: 'An explicit current cycle must remain authoritative.',
      );
    },
  );

  for (final kind in DailyRecordKind.values) {
    test(
      '${kind.name} dates use saved day, pond, crop and deletion state',
      () async {
        _seed(
          {
            kind: [
              _row(kind, 'backdated', '2026-10-15'),
              _row(kind, 'same-day-second', '2026-10-15'),
              _row(kind, 'other-day', '2026-10-20'),
              _row(kind, 'other-pond', '2026-10-21', {'pond_id': 'other'}),
              _row(kind, 'old-crop-same-day', '2026-10-20', {'crop_id': 'old'}),
              _row(kind, 'before-cycle', '2026-09-30'),
              _row(kind, 'future', '2026-10-28'),
              _row(kind, 'deleted', '2026-10-22', {'deleted': true}),
              _row(kind, 'deleted-at', '2026-10-23', {
                'deleted_at': '2026-10-27T01:00:00Z',
              }),
              _row(kind, 'tombstone', '2026-10-24'),
              // Creation time is never substituted for a missing recorded date.
              {
                'id': 'missing-day',
                'pond_id': 'pond',
                'created_at': '2026-10-25T03:00:00Z',
              },
            ],
          },
          deleted: ['tombstone'],
        );
        final repo = DailyRecordRepository(demo: true, now: () => _now);
        expect(await repo.recordedDates(_pond, kind), [
          DateTime(2026, 10, 20),
          DateTime(2026, 10, 15),
        ]);
        expect(
          await repo.latestForDate(_pond, kind, DateTime(2026, 10, 21)),
          isNull,
        );
        expect(
          await repo.latestForDate(_pond, kind, DateTime(2026, 9, 30)),
          isNull,
        );
        expect(
          await repo.latestForDate(_pond, kind, DateTime(2026, 10, 28)),
          isNull,
        );
      },
    );
  }

  test(
    'latest saved input uses update/create order and preserves raw readings',
    () async {
      _seed({
        DailyRecordKind.water: [
          _row(DailyRecordKind.water, 'updated', '2026-10-15', {
            'created_at': '2026-10-25T00:00:00Z',
            'updated_at': '2026-10-27T02:30:00Z',
            'ph': 8.2,
            'notes': 'Retain saved note',
          }),
          _row(DailyRecordKind.water, 'newer-created', '2026-10-15', {
            'created_at': '2026-10-27T02:20:00Z',
            'updated_at': '2026-10-27T02:20:00Z',
            'ph': 7.9,
          }),
          _row(DailyRecordKind.water, 'older', '2026-10-15', {'ph': 7.8}),
        ],
      });
      final saved = await DailyRecordRepository(
        demo: true,
        now: () => _now,
      ).latestForDate(_pond, DailyRecordKind.water, DateTime(2026, 10, 15, 18));
      expect(saved!['id'], 'updated');
      expect(saved['ph'], 8.2);
      expect(saved['notes'], 'Retain saved note');
      expect(saved['report_date'], '2026-10-15');
    },
  );

  test(
    'legacy sampling without ID survives and kind/day misses return no record',
    () async {
      _seed({
        DailyRecordKind.sampling: [
          {
            'pond_id': 'pond',
            'sample_date': '2026-10-15',
            'count_value': 65,
            'notes': 'Sample',
          },
        ],
      });
      final repo = DailyRecordRepository(demo: true, now: () => _now);
      final saved = await repo.latestForDate(
        _pond,
        DailyRecordKind.sampling,
        DateTime(2026, 10, 15),
      );
      expect(saved!['count_value'], 65);
      expect(saved['id'], isA<String>());
      expect(saved['updated_at'], isA<String>());
      final reloaded = await repo.latestForDate(
        _pond,
        DailyRecordKind.sampling,
        DateTime(2026, 10, 15),
      );
      expect(reloaded!['id'], saved['id']);
      expect(reloaded['updated_at'], saved['updated_at']);
      expect(
        await repo.latestForDate(
          _pond,
          DailyRecordKind.harvest,
          DateTime(2026, 10, 15),
        ),
        isNull,
      );
      expect(
        await repo.latestForDate(
          _pond,
          DailyRecordKind.sampling,
          DateTime(2026, 10, 16),
        ),
        isNull,
      );
      expect(await repo.recordedDates(_pond, DailyRecordKind.water), isEmpty);
    },
  );

  test(
    'created time supplies saved ordering for rows without an update time',
    () async {
      _seed({
        DailyRecordKind.water: [
          _row(DailyRecordKind.water, 'new', '2026-10-15', {
            'created_at': '2026-10-27T02:45:00Z',
          }),
          _row(DailyRecordKind.water, 'older-update', '2026-10-15', {
            'updated_at': '2026-10-27T02:30:00Z',
          }),
        ],
      });
      expect(
        (await DailyRecordRepository(demo: true, now: () => _now).latestForDate(
          _pond,
          DailyRecordKind.water,
          DateTime(2026, 10, 15),
        ))!['id'],
        'new',
      );
    },
  );

  test(
    'legacy application and tray timestamps use India date, not UTC/created date',
    () async {
      _seed({
        DailyRecordKind.treatment: [
          {
            'pond_id': 'pond',
            'application_date': '2026-10-14T20:00:00Z',
            'created_at': '2026-10-27T00:00:00Z',
          },
        ],
        DailyRecordKind.tray: [
          {
            'pond_id': 'pond',
            'feeding_at': '2026-10-14T20:30:00Z',
            'checking_at': '2026-10-14T22:00:00Z',
          },
        ],
      });
      final repo = DailyRecordRepository(demo: true, now: () => _now);
      for (final kind in [DailyRecordKind.treatment, DailyRecordKind.tray]) {
        expect(await repo.recordedDates(_pond, kind), [DateTime(2026, 10, 15)]);
        expect(
          await repo.latestForDate(_pond, kind, DateTime(2026, 10, 15)),
          isNotNull,
        );
      }
    },
  );

  test(
    'known cycle ID can come from saved cycle rows and closed cycle bounds apply',
    () async {
      _seed(
        {
          DailyRecordKind.sampling: [
            _row(DailyRecordKind.sampling, 'included', '2026-10-15'),
            _row(DailyRecordKind.sampling, 'old', '2026-10-15', {
              'crop_id': 'old',
            }),
            _row(DailyRecordKind.sampling, 'after-close', '2026-10-16'),
          ],
        },
        cycles: [
          {'id': 'current', 'pond_id': 'pond', 'stocking_date': '2026-10-01'},
        ],
      );
      final data = {..._pond.data}..remove('current_crop_id');
      final closed = QuickPond({
        ...data,
        'status': 'CLOSED',
        'closed_at': '2026-10-15T18:00:00Z',
      });
      final repo = DailyRecordRepository(demo: true, now: () => _now);
      expect(await repo.recordedDates(closed, DailyRecordKind.sampling), [
        DateTime(2026, 10, 15),
      ]);
      expect(
        (await repo.latestForDate(
          closed,
          DailyRecordKind.sampling,
          DateTime(2026, 10, 15),
        ))!['id'],
        'included',
      );
      expect(
        await repo.recordedDates(
          QuickPond({...data, 'stocking_date': null}),
          DailyRecordKind.sampling,
        ),
        isEmpty,
      );
    },
  );

  test(
    'harvest retention excludes deal finalizations and keeps partial/full records',
    () async {
      _seed({
        DailyRecordKind.harvest: [
          _row(DailyRecordKind.harvest, 'partial', '2026-10-15', {
            'is_partial': true,
          }),
          _row(DailyRecordKind.harvest, 'full', '2026-10-16', {
            'is_partial': false,
          }),
          _row(DailyRecordKind.harvest, 'deal', '2026-10-17', {
            'source': 'DEAL_FINALIZATION',
          }),
        ],
      });
      final repo = DailyRecordRepository(demo: true, now: () => _now);
      expect(await repo.recordedDates(_pond, DailyRecordKind.harvest), [
        DateTime(2026, 10, 16),
        DateTime(2026, 10, 15),
      ]);
      expect(
        (await repo.latestForDate(
          _pond,
          DailyRecordKind.harvest,
          DateTime(2026, 10, 15),
        ))!['is_partial'],
        isTrue,
      );
    },
  );

  test(
    'concurrent live kinds use one authorized cycle snapshot and preserve redaction',
    () async {
      final requests = <http.Request>[];
      final release = Completer<void>();
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          Object data;
          if (request.url.path.endsWith('/pond_crop_cycles')) {
            data = {
              'id': 'current',
              'pond_id': 'pond',
              'stocking_date': '2026-10-01',
            };
          } else {
            await release.future;
            data = {
              'cycle': {'id': 'current', 'pond_id': 'pond'},
              'can_view_financials': false,
              for (final kind in DailyRecordKind.values)
                _sections[kind]!: [
                  _row(
                    kind,
                    kind.name,
                    '2026-10-15',
                    kind == DailyRecordKind.harvest
                        ? {
                            'weight_kg': 100,
                            'count_per_kg': 50,
                            'is_partial': true,
                          }
                        : {},
                  ),
                  _row(kind, 'foreign', '2026-10-16', {'pond_id': 'foreign'}),
                  _row(kind, 'previous-crop', '2026-10-17', {
                    'crop_id': 'previous',
                  }),
                ],
            };
          }
          return http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = DailyRecordRepository(
        demo: false,
        client: client,
        now: () => _now,
      );
      final dates = [
        for (final kind in DailyRecordKind.values)
          repo.recordedDates(_pond, kind),
      ];
      final latest = repo.latestForDate(
        _pond,
        DailyRecordKind.harvest,
        DateTime(2026, 10, 15),
      );
      release.complete();
      for (final result in await Future.wait(dates)) {
        expect(result, [DateTime(2026, 10, 15)]);
      }
      final harvest = (await latest)!;
      expect(harvest.containsKey('price_per_kg'), isFalse);
      expect(harvest.containsKey('total_price'), isFalse);
      expect(harvest.containsKey('buyer_name'), isFalse);
      expect(harvest['weight_kg'], 100);
      expect(requests, hasLength(2));
      expect(requests.first.url.queryParameters['pond_id'], 'eq.pond');
      expect(
        requests.first.url.queryParameters['stocking_date'],
        'eq.2026-10-01',
      );
      expect(requests.first.url.queryParameters['id'], 'eq.current');
      expect(jsonDecode(requests.last.body), {
        'p_pond': 'pond',
        'p_crop': 'current',
      });
      expect(
        requests.any((r) => r.url.path.contains('pond_cycle_record_links')),
        isFalse,
      );

      // Invalidating retained forms must not reuse a persistent stale snapshot.
      await repo.recordedDates(_pond, DailyRecordKind.feed);
      expect(requests, hasLength(4));
    },
  );

  test(
    'post-save invalidation starts a fresh snapshot while an old read is pending',
    () async {
      final oldStarted = Completer<void>(), freshStarted = Completer<void>();
      final oldResult = Completer<Map<String, dynamic>>();
      final freshResult = Completer<Map<String, dynamic>>();
      var snapshots = 0, cropReads = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          final Object data;
          if (request.url.path.endsWith('/pond_crop_cycles')) {
            cropReads++;
            data = {
              'id': 'current',
              'pond_id': 'pond',
              'stocking_date': '2026-10-01',
            };
          } else if (++snapshots == 1) {
            oldStarted.complete();
            data = await oldResult.future;
          } else {
            freshStarted.complete();
            data = await freshResult.future;
          }
          return http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = DailyRecordRepository(
        demo: false,
        client: client,
        now: () => _now,
      );
      final staleRead = repo.recordedDates(_pond, DailyRecordKind.feed);
      await oldStarted.future;
      repo.invalidatePond('unrelated-pond');
      final coalescedOld = repo.recordedDates(_pond, DailyRecordKind.feed);
      repo.invalidatePond('pond');
      final freshRead = repo.recordedDates(_pond, DailyRecordKind.feed);
      await freshStarted.future;

      oldResult.complete({
        'cycle': {'id': 'current', 'pond_id': 'pond'},
        'feeds': [_row(DailyRecordKind.feed, 'before-write', '2026-10-15')],
      });
      expect(await staleRead, [DateTime(2026, 10, 15)]);
      expect(await coalescedOld, [DateTime(2026, 10, 15)]);
      // Finishing the stale request must not evict the newer pending snapshot.
      final coalescedFresh = repo.recordedDates(_pond, DailyRecordKind.water);
      freshResult.complete({
        'cycle': {'id': 'current', 'pond_id': 'pond'},
        'feeds': [_row(DailyRecordKind.feed, 'after-write', '2026-10-16')],
        'water_reports': [
          _row(DailyRecordKind.water, 'after-write-water', '2026-10-16'),
        ],
      });
      expect(await freshRead, [DateTime(2026, 10, 16)]);
      expect(await coalescedFresh, [DateTime(2026, 10, 16)]);
      expect(snapshots, 2);
      expect(cropReads, 2);
    },
  );

  test(
    'missing live crop returns empty and denied access does not look like no data',
    () async {
      for (final denied in [false, true]) {
        var calls = 0;
        final client = SupabaseClient(
          'https://example.invalid',
          'test-key',
          httpClient: MockClient((request) async {
            calls++;
            return http.Response(
              denied ? '{"code":"42501","message":"Denied"}' : 'null',
              denied ? 403 : 200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }),
        );
        addTearDown(client.dispose);
        final repo = DailyRecordRepository(
          demo: false,
          client: client,
          now: () => _now,
        );
        if (denied) {
          await expectLater(
            repo.recordedDates(_pond, DailyRecordKind.sampling),
            throwsA(
              isA<FormatException>().having(
                (error) => error.message,
                'message',
                contains('access'),
              ),
            ),
          );
        } else {
          expect(
            await repo.recordedDates(_pond, DailyRecordKind.sampling),
            isEmpty,
          );
        }
        expect(calls, 1);
      }
    },
  );

  test(
    'providers reload fresh rows after invalidation instead of overwriting drafts',
    () async {
      _seed({});
      final repo = DailyRecordRepository(demo: true, now: () => _now);
      final container = ProviderContainer(
        overrides: [dailyRecordRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final key = (pond: _pond, kind: DailyRecordKind.sampling);
      final subscription = container.listen(
        dailyRecordDatesProvider(key),
        (_, _) {},
      );
      addTearDown(subscription.close);
      expect(
        await container.read(dailyRecordDatesProvider(key).future),
        isEmpty,
      );
      _seed({
        DailyRecordKind.sampling: [
          _row(DailyRecordKind.sampling, 'new', '2026-10-15'),
        ],
      });
      container.invalidate(dailyRecordDatesProvider);
      expect(await container.read(dailyRecordDatesProvider(key).future), [
        DateTime(2026, 10, 15),
      ]);
    },
  );
}
