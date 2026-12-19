import 'dart:convert';

import 'package:aqualedger_mobile/core/data/pond_activity_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_activity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fixtures/pond_activity.dart';

void main() {
  test('Add, Edit and Delete show saved, updated and removed quantities', () {
    final add = pondActivity('add');
    final edit = pondActivity('edit', type: 'Edit', quantity: 25);
    final delete = pondActivity('delete', type: 'Delete', quantity: 25);
    expect(add.quantity, '8 kg');
    expect(edit.before!['quantity'], 23);
    expect(edit.quantity, '25 kg');
    expect(delete.quantity, '25 kg');
    expect(delete.after, isNull);
    expect(
      pondActivity('pond', category: 'Pond', quantity: null).quantity,
      '—',
    );
    expect(
      pondActivityQuantity({'quantity': 125000, 'unit': 'PL'}),
      '1,25,000 PL',
    );
    expect(pondActivityQuantity({'quantity': 2.125, 'unit': 'kg'}), '2.125 kg');
  });

  test(
    'snapshots survive changes to source maps and reject incomplete edits',
    () {
      final json = pondActivityJson('snapshot');
      final activity = PondActivity.fromJson(json);
      (json['after_value'] as Map)['quantity'] = 99;
      expect(activity.quantity, '8 kg');
      expect(() => activity.after!['quantity'] = 100, throwsUnsupportedError);
      expect(
        () => PondActivity.fromJson({
          ...pondActivityJson('old'),
          'activity_type': 'Edit',
          'before_value': null,
        }),
        throwsFormatException,
      );
    },
  );

  test(
    'repository uses exact farm and stable timestamp/key cursor with lookahead',
    () async {
      final requests = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://local.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/get_pond_activity');
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode([
              pondActivityJson('c'),
              pondActivityJson('b'),
              pondActivityJson('a'),
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repository = PondActivityRepository(demo: false, client: client);
      final first = await repository.load('farm-one', pageSize: 2);
      expect(first.items.map((e) => e.key), ['c', 'b']);
      expect(first.hasMore, isTrue);
      expect(requests.single, {
        'p_farm': 'farm-one',
        'p_before_at': null,
        'p_before_key': null,
        'p_limit': 3,
      });
      await repository.load(
        'farm-one',
        before: first.items.last,
        pageSize: 1000,
      );
      expect(requests.last['p_before_key'], 'b');
      expect(
        requests.last['p_before_at'],
        first.items.last.occurredAt.toIso8601String(),
      );
      expect(requests.last['p_limit'], 101);
    },
  );

  test(
    'legacy demo records are not reconstructed into invented activity',
    () async {
      final page = await PondActivityRepository(demo: true).load('farm');
      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
    },
  );
}
