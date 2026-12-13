import 'package:aqualedger_mobile/core/domain/pond_list_sort.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

PondSummary pond(
  String id,
  String name,
  int doc, {
  bool ready = false,
  bool closed = false,
}) => PondSummary(
  id: id,
  name: name,
  species: Species.vannamei,
  doc: doc,
  purchasedPl: ready ? 0 : 1000,
  cycleClosed: closed,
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
  test('equal names have stable order independent of source order', () {
    final a = pond('a', 'Pond 2', 30), b = pond('b', 'POND 2', 30);
    expect(comparePondsForList(a, b, PondListSort.doc), lessThan(0));
    expect(comparePondsForList(b, a, PondListSort.pondName), greaterThan(0));
  });
}
