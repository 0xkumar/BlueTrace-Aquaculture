import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _row(
  String id, {
  String? cropId,
  Object? count = 50,
  Object? biomass = 100,
  Object? population = 8000,
  Object? availablePl = 10000,
  Object? survival = 80,
  Object? feed = 10,
  bool feedComplete = true,
  bool canViewValue = true,
  bool retained = false,
}) => {
  'pond_id': id,
  'crop_id': cropId ?? 'crop-$id',
  'species': 'VANNAMEI',
  'count_value': count,
  'biomass_kg': biomass,
  'estimated_population': population,
  'available_pl': availablePl,
  'survival_percent': survival,
  'total_feed_kg': feed,
  'total_feed_complete': feedComplete,
  'can_view_value': canViewValue,
  'has_retained_estimate': retained,
};

RunningFarmPondData _input(
  String id, {
  String? cropId,
  double? count = 50,
  double? biomass = 100,
  double? population = 8000,
  double? availablePl = 10000,
  double? survival = 80,
  double? feed = 10,
  bool feedComplete = true,
  bool canViewValue = true,
  bool retained = false,
}) => RunningFarmPondData.fromJson(
  _row(
    id,
    cropId: cropId,
    count: count,
    biomass: biomass,
    population: population,
    availablePl: availablePl,
    survival: survival,
    feed: feed,
    feedComplete: feedComplete,
    canViewValue: canViewValue,
    retained: retained,
  ),
);

ReferencePrice _price(
  double count,
  double amount, {
  String market = 'India',
  Species species = Species.vannamei,
}) => ReferencePrice(
  species: species,
  count: count,
  pricePerKg: amount,
  market: market,
);

Map<String, Object?> _priceRow(
  double count,
  double amount, {
  String market = 'India',
}) => {
  'id': '$market-$count',
  'species': 'VANNAMEI',
  'count_value': count,
  'price_per_kg': amount,
  'market_location': market,
};

http.Response _json(http.Request request, Object? body, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

SupabaseClient _client(Future<http.Response> Function(http.Request) respond) {
  final client = SupabaseClient(
    'https://example.invalid',
    'test-key',
    httpClient: MockClient(respond),
  );
  addTearDown(client.dispose);
  return client;
}

void main() {
  group('running farm aggregation', () {
    test('an uncounted DOC 0 pond does not hide a valued DOC 47 pond', () {
      final prices = [_price(100, 280)];
      final valued = _input('doc-47', count: 100);
      final opening = _input('doc-0', count: null, biomass: 2);
      final partial = FarmOverviewTotals.fromInputs([
        valued,
        opening,
      ], prices: prices);
      expect(partial.runningValueRupees, 28000);
      expect(partial.valuedPondCount, 1);
      expect(partial.pondCount, 2);
      expect(partial.biomassKg, 102);
      expect(partial.feedKg, 20);
      expect(partial.survivalPercent, 80);

      final complete = FarmOverviewTotals.fromInputs([
        valued,
        _input('doc-0', count: 100, biomass: 2),
      ], prices: prices);
      expect(complete.runningValueRupees, 28560);
      expect(complete.valuedPondCount, 2);
    });

    test('unavailable valuation inputs only omit their own pond', () {
      for (final unavailable in [
        _input('missing-biomass', count: 100, biomass: null),
        _input('missing-price', count: 80),
        _input('restricted', count: 100, canViewValue: false),
        _input('invalid-count', count: double.nan),
        _input('out-of-range', count: 250),
      ]) {
        for (final ponds in [
          [_input('valued', count: 100), unavailable],
          [unavailable, _input('valued', count: 100)],
        ]) {
          final totals = FarmOverviewTotals.fromInputs(
            ponds,
            prices: [_price(100, 280)],
          );
          expect(totals.runningValueRupees, 28000);
          expect(totals.valuedPondCount, 1);
          expect(totals.pondCount, 2);
        }
      }
    });

    test('a valid zero valuation remains known in a partial total', () {
      final totals = FarmOverviewTotals.fromInputs(
        [_input('valued', count: 100), _input('uncounted', count: null)],
        prices: [_price(100, 0)],
      );
      expect(totals.runningValueRupees, 0);
      expect(totals.valuedPondCount, 1);
    });

    test('an overflowing sum never becomes a truncated partial total', () {
      final totals = FarmOverviewTotals.fromInputs(
        [_input('large-a', biomass: 1e12), _input('large-b', biomass: 1e12)],
        prices: [_price(50, 60)],
      );
      expect(totals.runningValueRupees, isNull);
    });

    test(
      'five count-eligible ponds supply value; all ten supply other cards',
      () {
        final counts = [
          40.0,
          50.0,
          100.0,
          160.0,
          200.0,
          201.0,
          220.0,
          250.0,
          300.0,
          400.0,
        ];
        final totals = FarmOverviewTotals.fromInputs(
          [
            for (var i = 0; i < counts.length; i++)
              _input('pond-$i', count: counts[i]),
          ],
          prices: [
            _price(40, 400),
            _price(50, 350),
            _price(100, 280),
            _price(160, 200),
            _price(200, 150),
          ],
        );

        expect(totals.pondCount, 10);
        expect(totals.runningValueRupees, 138000);
        expect(totals.valuedPondCount, 5);
        expect(totals.above200PondCount, 5);
        expect(totals.biomassKg, 1000);
        expect(totals.feedKg, 100);
        expect(totals.survivalPercent, 80);
      },
    );

    test(
      '200 is eligible and 200.01 is excluded even with a saved exact price',
      () {
        final totals = FarmOverviewTotals.fromInputs(
          [_input('eligible', count: 200), _input('excluded', count: 200.01)],
          prices: [_price(200, 150), _price(200.01, 999)],
        );

        expect(totals.runningValueRupees, 15000);
        expect(totals.valuedPondCount, 1);
        expect(totals.above200PondCount, 1);
        expect(totals.biomassKg, 200);
        expect(totals.feedKg, 20);
      },
    );

    test(
      'exact Admin prices take priority throughout the eligible count range',
      () {
        final totals = FarmOverviewTotals.fromInputs(
          [
            _input('120', count: 120, biomass: 1),
            _input('160', count: 160, biomass: 1),
            _input('200', count: 200, biomass: 1),
          ],
          prices: [
            _price(100, 280),
            _price(120, 333),
            _price(160, 222),
            _price(200, 150),
          ],
        );
        expect(totals.runningValueRupees, 705);
        expect(totals.valuedPondCount, 3);
      },
    );

    test(
      'all counts above 200 have zero eligible value and complete coverage counts',
      () {
        final totals = FarmOverviewTotals.fromInputs([
          _input('a', count: 201),
          _input('b', count: 300),
        ], prices: null);
        expect(totals.runningValueRupees, 0);
        expect(totals.valuedPondCount, 0);
        expect(totals.above200PondCount, 2);
        expect(totals.biomassKg, 200);
        expect(totals.feedKg, 20);
      },
    );

    test(
      'an excluded pond with unknown biomass does not block eligible value',
      () {
        final totals = FarmOverviewTotals.fromInputs(
          [_input('eligible'), _input('over-200', count: 250, biomass: null)],
          prices: [_price(50, 350)],
        );
        expect(totals.runningValueRupees, 35000);
        expect(totals.valuedPondCount, 1);
        expect(totals.above200PondCount, 1);
        expect(totals.biomassKg, isNull);
        expect(totals.feedKg, 20);
      },
    );

    test(
      'missing count, eligible biomass or required price makes value unknown',
      () {
        final cases = [
          (
            pond: _input('unknown-count', count: null),
            prices: [_price(50, 350)],
          ),
          (
            pond: _input('unknown-biomass', biomass: null),
            prices: [_price(50, 350)],
          ),
          (pond: _input('unknown-price'), prices: <ReferencePrice>[]),
        ];
        for (final entry in cases) {
          final totals = FarmOverviewTotals.fromInputs([
            entry.pond,
          ], prices: entry.prices);
          expect(totals.runningValueRupees, isNull);
          expect(totals.feedKg, 10);
        }
      },
    );

    test(
      'nursery-adjusted available stock weights survival rather than original seed',
      () {
        final totals = FarmOverviewTotals.fromInputs(
          [
            _input(
              'source',
              population: 30000,
              availablePl: 40000,
              survival: 75,
              feed: 60,
            ),
            _input(
              'destination',
              population: 57000,
              availablePl: 60000,
              survival: 95,
              feed: 60,
            ),
          ],
          prices: [_price(50, 350)],
        );
        expect(totals.survivalPercent, 87);
        expect(totals.feedKg, 120);
      },
    );

    test(
      'missing per-pond survival stays unknown instead of inventing early 95 percent',
      () {
        final totals = FarmOverviewTotals.fromInputs(
          [_input('early', population: 9500, survival: null)],
          prices: [_price(50, 350)],
        );
        expect(totals.survivalPercent, isNull);
        expect(totals.biomassKg, 100);
        expect(totals.feedKg, 10);
      },
    );

    test(
      'fully shifted source requires no count or price and adds no stock',
      () {
        final totals = FarmOverviewTotals.fromInputs(
          [
            _input(
              'source',
              count: null,
              biomass: 0,
              population: 0,
              availablePl: 0,
              survival: null,
              feed: 0,
              canViewValue: false,
            ),
            _input(
              'destination',
              population: 8000,
              availablePl: 10000,
              feed: 60,
            ),
          ],
          prices: [_price(50, 350)],
        );
        expect(totals.runningValueRupees, 35000);
        expect(totals.valuedPondCount, 1);
        expect(totals.biomassKg, 100);
        expect(totals.feedKg, 60);
        expect(totals.survivalPercent, 80);
      },
    );

    test(
      'unknown or incomplete feed does not suppress biology or valuation',
      () {
        for (final pond in [
          _input('missing-feed', feed: null),
          _input('incomplete-feed', feedComplete: false),
        ]) {
          final totals = FarmOverviewTotals.fromInputs(
            [pond],
            prices: [_price(50, 350)],
          );
          expect(totals.feedKg, isNull);
          expect(totals.biomassKg, 100);
          expect(totals.survivalPercent, 80);
          expect(totals.runningValueRupees, 35000);
        }
      },
    );

    test('retained estimate warning survives aggregation', () {
      final totals = FarmOverviewTotals.fromInputs(
        [_input('current'), _input('retained', retained: true)],
        prices: [_price(50, 350)],
      );
      expect(totals.hasRetainedEstimates, isTrue);
      expect(totals.biomassKg, 200);
      expect(totals.runningValueRupees, 70000);
    });

    test('no running crops has zero totals and no survival denominator', () {
      final totals = FarmOverviewTotals.fromInputs([], prices: null);
      expect(totals.pondCount, 0);
      expect(totals.runningValueRupees, 0);
      expect(totals.biomassKg, 0);
      expect(totals.feedKg, 0);
      expect(totals.survivalPercent, isNull);
    });

    test('duplicate ponds or crop identities reject double-counted totals', () {
      for (final inputs in [
        [_input('same', cropId: 'crop-1'), _input('same', cropId: 'crop-2')],
        [_input('pond-1', cropId: 'same'), _input('pond-2', cropId: 'same')],
      ]) {
        expect(
          () =>
              FarmOverviewTotals.fromInputs(inputs, prices: [_price(50, 350)]),
          throwsFormatException,
        );
      }
    });

    test('India prices cannot borrow another market or species rate', () {
      final totals = FarmOverviewTotals.fromInputs(
        [_input('pond')],
        prices: [
          _price(50, 999, market: 'Nellore'),
          _price(50, 888, species: Species.tiger),
        ],
      );
      expect(totals.runningValueRupees, isNull);
      expect(totals.feedKg, 10);
    });

    test('currency matches decimal database rounding before summing ponds', () {
      final decimal = FarmOverviewTotals.fromInputs(
        [_input('decimal', biomass: 1000.002)],
        prices: [_price(50, 322.50)],
      );
      expect(decimal.runningValueRupees, 322500.65);
      final halves = FarmOverviewTotals.fromInputs(
        [_input('half-a', biomass: .001), _input('half-b', biomass: .001)],
        prices: [_price(50, 5)],
      );
      expect(halves.runningValueRupees, .02);
    });

    test('currency exceeding exact supported precision is unavailable', () {
      final totals = FarmOverviewTotals.fromInputs(
        [_input('overflow', biomass: 1e18)],
        prices: [_price(50, 350)],
      );
      expect(totals.runningValueRupees, isNull);
      expect(totals.feedKg, 10);
    });

    test(
      'conflicting saved prices and denied financial access preserve other cards',
      () {
        for (final scenario in [
          (
            pond: _input('conflict'),
            prices: [_price(50, 350), _price(50, 360)],
          ),
          (
            pond: _input('restricted', canViewValue: false),
            prices: [_price(50, 350)],
          ),
        ]) {
          final totals = FarmOverviewTotals.fromInputs([
            scenario.pond,
          ], prices: scenario.prices);
          expect(totals.runningValueRupees, isNull);
          expect(totals.biomassKg, 100);
          expect(totals.feedKg, 10);
        }
      },
    );

    test(
      'verified numeric strings parse while invalid quantities stay unavailable',
      () {
        final data = RunningFarmPondData.fromJson(
          _row(
            'strings',
            count: '50',
            biomass: '100.25',
            population: '8000',
            availablePl: '10000',
            feed: '10.5',
          ),
        );
        expect(data.count, 50);
        expect(data.biomassKg, 100.25);
        expect(data.feedKg, 10.5);
        final invalid = RunningFarmPondData.fromJson(
          _row(
            'invalid',
            count: 'NaN',
            biomass: '-1',
            population: 'Infinity',
            feed: 'not-a-number',
          ),
        );
        expect(invalid.count, isNull);
        expect(invalid.biomassKg, isNull);
        expect(invalid.population, isNull);
        expect(invalid.feedKg, isNull);
      },
    );
  });

  group('authoritative overview repository', () {
    test(
      'loads one RPC and current India list without raw history or lifetime feed',
      () async {
        final requests = <http.Request>[];
        final client = _client((request) async {
          requests.add(request);
          switch (request.url.pathSegments.last) {
            case 'get_running_farm_overview_inputs':
              expect(request.method, 'POST');
              return _json(request, [_row('current')]);
            case 'current_reference_shrimp_prices':
              expect(
                request.url.queryParameters['market_location'],
                'eq.India',
              );
              expect(request.url.queryParameters['count_value'], 'lte.200');
              expect(
                request.url.queryParameters,
                isNot(contains('price_date')),
              );
              return _json(request, [
                _priceRow(50, 350),
                _priceRow(50, 999, market: 'Nellore'),
                _priceRow(201, 999),
              ]);
            default:
              throw StateError('Unexpected raw data request: ${request.url}');
          }
        });
        final totals = await FarmerDashboardRepository(
          demo: false,
          client: client,
        ).overview([], DemoAppRepository());
        expect(requests, hasLength(2));
        expect(totals.runningValueRupees, 35000);
        expect(totals.biomassKg, 100);
        expect(totals.feedKg, 10);
      },
    );

    test(
      'refresh replaces a saved market rate without changing farm quantities',
      () async {
        var saved = [_priceRow(50, 350)];
        final client = _client(
          (request) async => _json(
            request,
            request.url.pathSegments.last == 'get_running_farm_overview_inputs'
                ? [_row('current')]
                : saved,
          ),
        );
        final repository = FarmerDashboardRepository(
          demo: false,
          client: client,
        );
        final before = await repository.overview([], DemoAppRepository());
        saved = [_priceRow(50, 400)];
        final after = await repository.overview([], DemoAppRepository());
        expect(before.runningValueRupees, 35000);
        expect(after.runningValueRupees, 40000);
        expect(after.biomassKg, before.biomassKg);
        expect(after.feedKg, before.feedKg);
        saved = [];
        expect(
          (await repository.overview(
            [],
            DemoAppRepository(),
          )).runningValueRupees,
          isNull,
        );
      },
    );

    test(
      'price failure leaves verified feed, biomass and survival available',
      () async {
        final client = _client(
          (request) async =>
              request.url.pathSegments.last ==
                  'get_running_farm_overview_inputs'
              ? _json(request, [_row('current')])
              : _json(request, {
                  'code': '42501',
                  'message': 'Prices unavailable',
                }, status: 403),
        );
        final totals = await FarmerDashboardRepository(
          demo: false,
          client: client,
        ).overview([], DemoAppRepository());
        expect(totals.runningValueRupees, isNull);
        expect(totals.biomassKg, 100);
        expect(totals.feedKg, 10);
        expect(totals.survivalPercent, 80);
      },
    );

    test(
      'all-over-200 and empty farms avoid an unnecessary price request',
      () async {
        for (final rows in [
          <Map<String, dynamic>>[],
          [_row('over', count: 201)],
        ]) {
          var requestCount = 0;
          final client = _client((request) async {
            requestCount++;
            expect(
              request.url.pathSegments.last,
              'get_running_farm_overview_inputs',
            );
            return _json(request, rows);
          });
          final totals = await FarmerDashboardRepository(
            demo: false,
            client: client,
          ).overview([], DemoAppRepository());
          expect(requestCount, 1);
          expect(totals.runningValueRupees, 0);
        }
      },
    );

    test(
      'unknown counts avoid price fetch but remain an unknown farm value',
      () async {
        final client = _client((request) async {
          expect(
            request.url.pathSegments.last,
            'get_running_farm_overview_inputs',
          );
          return _json(request, [_row('unknown', count: null)]);
        });
        final totals = await FarmerDashboardRepository(
          demo: false,
          client: client,
        ).overview([], DemoAppRepository());
        expect(totals.runningValueRupees, isNull);
        expect(totals.feedKg, 10);
      },
    );

    test(
      'malformed RPC shape and crop identities cannot masquerade as zero totals',
      () async {
        for (final payload in [
          {'unexpected': []},
          [true],
          [
            {'pond_id': 'missing-crop', 'species': 'VANNAMEI'},
          ],
          [
            {..._row('unknown-species'), 'species': 'UNKNOWN'},
          ],
        ]) {
          final client = _client((request) async => _json(request, payload));
          await expectLater(
            FarmerDashboardRepository(
              demo: false,
              client: client,
            ).overview([], DemoAppRepository()),
            throwsFormatException,
          );
        }
      },
    );

    test(
      'RPC permission denial propagates instead of displaying a zero farm',
      () async {
        final client = _client(
          (request) async => _json(request, {
            'code': '42501',
            'message': 'Farm access denied',
          }, status: 403),
        );
        await expectLater(
          FarmerDashboardRepository(
            demo: false,
            client: client,
          ).overview([], DemoAppRepository()),
          throwsA(
            isA<PostgrestException>().having(
              (error) => error.code,
              'code',
              '42501',
            ),
          ),
        );
      },
    );

    test('missing RPC reports the required database update', () async {
      final client = _client(
        (request) async => _json(request, {
          'code': 'PGRST202',
          'message': 'Function is missing',
        }, status: 404),
      );
      await expectLater(
        FarmerDashboardRepository(
          demo: false,
          client: client,
        ).overview([], DemoAppRepository()),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('database update'),
          ),
        ),
      );
    });
  });
}
