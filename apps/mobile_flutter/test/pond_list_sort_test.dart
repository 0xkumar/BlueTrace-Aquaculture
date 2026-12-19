import 'package:aqualedger_mobile/core/domain/pond_list_sort.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

PondSummary pond(
  String id,
  String name,
  int doc, {
  bool ready = false,
  bool closed = false,
  int preparationRecords = 0,
}) => PondSummary(
  id: id,
  name: name,
  species: Species.vannamei,
  doc: doc,
  purchasedPl: ready ? 0 : 1000,
  cycleClosed: closed,
  preparationRecordCount: preparationRecords,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: ready ? DataStatus.unstocked : DataStatus.good,
);
void main() {
  test(
    'DOC descends, ties use natural names, DOC zero precedes ready ponds',
    () {
      final ponds = [
        pond('ten', 'Pond 10', 30),
        pond('ready', 'A ready pond', 0, ready: true),
        pond('zero', 'Pond zero', 0),
        pond('two', 'pond 2', 30),
        pond('closed', 'Closed pond', 120, closed: true),
        pond('old', 'Pond old', 80),
      ];
      ponds.sort((a, b) => comparePondsForList(a, b, PondListSort.doc));
      expect(ponds.map((p) => p.id), [
        'old',
        'two',
        'ten',
        'zero',
        'ready',
        'closed',
      ]);
    },
  );
  test('name order ignores letter case and handles numerical pond names', () {
    final ponds = [
      pond('ten', 'Pond 10', 70),
      pond('two', 'pond 2', 20),
      pond('one', 'Pond 1', 0, ready: true),
      pond('large', 'Pond 999999999999999999999', 50),
    ];
    ponds.sort((a, b) => comparePondsForList(a, b, PondListSort.pondName));
    expect(ponds.map((p) => p.id), ['one', 'two', 'ten', 'large']);
  });
  test(
    'default groups Running by DOC, Preparation, then Ready with natural names',
    () {
      final ponds = [
        pond('ready-early', 'A ready pond', 0, ready: true),
        pond(
          'prep-ten',
          'Preparation 10',
          0,
          ready: true,
          preparationRecords: 1,
        ),
        pond('running-ten', 'Pond 10', 30),
        pond(
          'prep-late',
          'Z preparation',
          120,
          closed: true,
          preparationRecords: 2,
        ),
        pond('fresh', 'Freshly stocked', 0),
        pond('ready-late', 'Z ready pond', 0, ready: true),
        pond(
          'prep-two',
          'preparation 2',
          0,
          ready: true,
          preparationRecords: 3,
        ),
        pond('running-two', 'pond 2', 30),
        pond('oldest', 'Oldest running pond', 80),
      ];
      ponds.sort((a, b) => comparePondsForList(a, b, PondListSort.doc));
      expect(ponds.map((pond) => pond.id), [
        'oldest',
        'running-two',
        'running-ten',
        'fresh',
        'prep-two',
        'prep-ten',
        'prep-late',
        'ready-early',
        'ready-late',
      ]);
    },
  );
  test('explicit Pond Name sort ignores status and DOC', () {
    final ponds = [
      pond('running', 'Pond 10', 120),
      pond('prep', 'Pond 2', 0, ready: true, preparationRecords: 1),
      pond('ready', 'Pond 1', 0, ready: true),
    ];
    ponds.sort((a, b) => comparePondsForList(a, b, PondListSort.pondName));
    expect(ponds.map((pond) => pond.id), ['ready', 'prep', 'running']);
  });
  test('equal names have stable order independent of source order', () {
    final a = pond('a', 'Pond 2', 30), b = pond('b', 'POND 2', 30);
    expect(comparePondsForList(a, b, PondListSort.doc), lessThan(0));
    expect(comparePondsForList(b, a, PondListSort.pondName), greaterThan(0));
  });

  test(
    'All uses descending DOC, alphabetical ties, then Preparation and Ready',
    () {
      final ponds = [
        pond('ready', 'A ready pond', 0, ready: true),
        pond(
          'prep',
          'A preparation pond',
          0,
          ready: true,
          preparationRecords: 1,
        ),
        pond('two', 'Pond 2', 50),
        pond('beta', 'Beta', 50),
        pond('ten', 'Pond 10', 50),
        pond('alpha', ' alpha ', 50),
        pond('oldest', 'Z oldest pond', 80),
        pond('fresh', 'A newly stocked pond', 0),
      ];
      ponds.sort(
        (a, b) => comparePondsForList(
          a,
          b,
          PondListSort.doc,
          alphabeticalNames: true,
        ),
      );
      expect(ponds.map((pond) => pond.id), [
        'oldest',
        'alpha',
        'beta',
        'ten',
        'two',
        'fresh',
        'prep',
        'ready',
      ]);
      expect(
        comparePondsForList(
          pond('a', 'POND A', 50),
          pond('b', 'pond a', 50),
          PondListSort.doc,
          alphabeticalNames: true,
        ),
        lessThan(0),
      );
    },
  );
}
