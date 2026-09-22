import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';

const hatchery = HatcherySummary(
  id: 'h1',
  companyName: 'Listed hatchery',
  location: 'Nellore',
  mobile: '123',
  rating: 4,
  availability: {Species.vannamei: true},
  updatedLabel: 'Today',
);
const farm = FarmChoice('demo-farm', 'My demo farm');
const pond = PondSummary(
  id: 'p1',
  farmId: 'demo-farm',
  name: 'Pond 1',
  species: Species.vannamei,
  doc: 0,
  todayFeedKg: 0,
  latestCount: null,
  countAgeDays: null,
  estimatedBiomassKg: null,
  status: DataStatus.missing,
);

void main() {
  final date = DateTime.now().subtract(const Duration(hours: 1));
  late SeedRepository repository;
  Future<String> purchase({
    String key = 'purchase1',
    int purchased = 700000,
    int bonus = 100000,
  }) => repository.request(
    farm: farm,
    hatchery: hatchery,
    species: Species.vannamei,
    purchased: purchased,
    bonus: bonus,
    price: 400,
    priceUnit: 'PER_1000_PL',
    date: date,
    batch: 'B1',
    key: key,
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({
      SeedRepository.pondsKey: [
        jsonEncode({
          'id': 'p1',
          'name': 'Pond 1',
          'farm_id': 'demo-farm',
          'species': 'VANNAMEI',
          'purchased_pl': 0,
          'bonus_pl': 0,
          'stocking_date': null,
        }),
      ],
    });
    repository = SeedRepository(demo: true);
  });
  test('proportional bonus is exact for the user example', () {
    expect(splitSeed(200000, 700000, 100000), (
      purchased: 175000,
      bonus: 25000,
    ));
  });
  test('all remaining PL exhaust both balances without rounding drift', () {
    var p = 7, b = 3;
    for (final total in [1, 2, 3, 4]) {
      final s = splitSeed(total, p, b);
      p -= s.purchased;
      b -= s.bonus;
      expect(p, greaterThanOrEqualTo(0));
      expect(b, greaterThanOrEqualTo(0));
    }
    expect(p + b, 0);
  });
  test('invalid allocations fail before save', () {
    for (final total in [-1, 0, 101]) {
      expect(() => splitSeed(total, 90, 10), throwsFormatException);
    }
  });
  test(
    'selection is persisted by ID, quantities and price remain exact',
    () async {
      final id = await purchase();
      final row = (await repository.purchases()).single;
      expect(row.id, id);
      expect(row.hatchery, hatchery.companyName);
      expect(row.farmId, farm.id);
      expect(row.status, 'PENDING');
      expect(row.amount, 280000);
      expect(row.remaining, 800000);
    },
  );
  test('price can be omitted without being converted to zero', () async {
    await repository.request(
      farm: farm,
      hatchery: hatchery,
      species: Species.vannamei,
      purchased: 700000,
      bonus: 100000,
      price: null,
      priceUnit: 'PER_1000_PL',
      date: date,
      batch: 'B1',
      key: 'no-price',
    );
    final row = (await repository.purchases()).single;
    expect(row.price, isNull);
    expect(row.amount, isNull);
  });
  test(
    'request retries cannot duplicate or silently change a purchase',
    () async {
      expect(await purchase(), await purchase());
      expect((await repository.purchases()).length, 1);
      await expectLater(purchase(purchased: 800000), throwsFormatException);
    },
  );
  test('pending purchase cannot be stocked', () async {
    await purchase();
    final row = (await repository.purchases()).single;
    await expectLater(
      repository.stock(
        pond: pond,
        purchase: row,
        supplier: '',
        species: Species.vannamei,
        purchased: 175000,
        bonus: 25000,
        date: date,
        key: 's1',
      ),
      throwsFormatException,
    );
  });
  test(
    'confirmed purchase can stock a pond and survives repository reload',
    () async {
      final id = await purchase();
      await repository.respond(id, true);
      final row = (await repository.purchases()).single;
      await repository.stock(
        pond: pond,
        purchase: row,
        supplier: '',
        species: row.species,
        purchased: 175000,
        bonus: 25000,
        date: date,
        key: 's1',
      );
      repository = SeedRepository(demo: true);
      expect((await repository.stocks('p1')).single.total, 200000);
      expect((await repository.purchases()).single.remaining, 600000);
      await repository.stock(
        pond: pond,
        purchase: row,
        supplier: '',
        species: row.species,
        purchased: 175000,
        bonus: 25000,
        date: date,
        key: 's1',
      );
      expect((await repository.stocks('p1')).length, 1);
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(
          prefs.getStringList(SeedRepository.pondsKey)!.single,
        )['purchased_pl'],
        175000,
      );
    },
  );
  test('stale purchase balance cannot overallocate', () async {
    final id = await purchase();
    await repository.respond(id, true);
    final row = (await repository.purchases()).single;
    await repository.stock(
      pond: pond,
      purchase: row,
      supplier: '',
      species: row.species,
      purchased: 700000,
      bonus: 100000,
      date: date,
      key: 's1',
    );
    await expectLater(
      repository.stock(
        pond: pond,
        purchase: row,
        supplier: '',
        species: row.species,
        purchased: 1,
        bonus: 0,
        date: date,
        key: 's2',
      ),
      throwsFormatException,
    );
  });
  test(
    'other supplier works without any purchase or hatchery acceptance',
    () async {
      await repository.stock(
        pond: pond,
        supplier: 'Village supplier',
        species: Species.vannamei,
        purchased: 100000,
        bonus: 5000,
        date: date,
        key: 's1',
      );
      final s = (await repository.stocks('p1')).single;
      expect(s.kind, 'EXTERNAL');
      expect(s.purchaseId, isNull);
      expect(s.total, 105000);
    },
  );
  test('a stocked pond cannot receive a second stocking source', () async {
    final id = await purchase();
    await repository.respond(id, true);
    final row = (await repository.purchases()).single;
    await repository.stock(
      pond: pond,
      purchase: row,
      supplier: '',
      species: row.species,
      purchased: 175000,
      bonus: 25000,
      date: date,
      key: 's1',
    );
    await expectLater(
      repository.stock(
        pond: pond,
        supplier: 'Other',
        species: row.species,
        purchased: 50000,
        bonus: 0,
        date: date,
        key: 's2',
      ),
      throwsFormatException,
    );
    expect((await repository.stocks('p1')).single.total, 200000);
    expect((await repository.purchases()).single.remaining, 600000);
  });
  test('stocking correction is locked after 48 hours', () async {
    await repository.stock(
      pond: pond,
      supplier: 'Village supplier',
      species: Species.vannamei,
      purchased: 100000,
      bonus: 0,
      date: date,
      key: 'locked-stock',
    );
    final saved = (await repository.stocks(pond.id)).single;
    final prefs = await SharedPreferences.getInstance();
    final rows = prefs.getStringList(SeedRepository.stockKey)!;
    final old = jsonDecode(rows.single) as Map<String, dynamic>;
    old['created_at'] = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 48, minutes: 1))
        .toIso8601String();
    await prefs.setStringList(SeedRepository.stockKey, [jsonEncode(old)]);
    await expectLater(
      repository.stock(
        pond: pond,
        supplier: 'Village supplier',
        species: Species.vannamei,
        purchased: 90000,
        bonus: 0,
        date: date,
        key: 'locked-correction',
        correction: saved,
      ),
      throwsFormatException,
    );
    expect((await repository.stocks(pond.id)).single.total, 100000);
  });
  test(
    'correction cannot exceed a purchase already allocated to another pond',
    () async {
      final pondB = PondSummary(
        id: 'p2',
        farmId: farm.id,
        name: 'Pond 2',
        species: Species.vannamei,
        doc: 0,
        todayFeedKg: 0,
        latestCount: null,
        countAgeDays: null,
        estimatedBiomassKg: null,
        status: DataStatus.unstocked,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(SeedRepository.pondsKey, [
        ...prefs.getStringList(SeedRepository.pondsKey)!,
        jsonEncode({
          'id': 'p2',
          'name': 'Pond 2',
          'farm_id': farm.id,
          'species': 'VANNAMEI',
          'purchased_pl': 0,
          'bonus_pl': 0,
          'stocking_date': null,
        }),
      ]);
      final id = await purchase(purchased: 100000, bonus: 0);
      await repository.respond(id, true);
      final agreement = (await repository.purchases()).single;
      await repository.stock(
        pond: pondB,
        purchase: agreement,
        supplier: '',
        species: agreement.species,
        purchased: 50000,
        bonus: 0,
        date: date,
        key: 'pond-b',
      );
      await repository.stock(
        pond: pond,
        purchase: agreement,
        supplier: '',
        species: agreement.species,
        purchased: 50000,
        bonus: 0,
        date: date,
        key: 'pond-a',
      );
      final pondAStock = (await repository.stocks(pond.id)).single;
      await expectLater(
        repository.stock(
          pond: pond,
          purchase: (await repository.purchases()).single,
          supplier: '',
          species: Species.vannamei,
          purchased: 100000,
          bonus: 0,
          date: date,
          key: 'correct-pond-a',
          correction: pondAStock,
        ),
        throwsFormatException,
      );
      expect((await repository.stocks(pond.id)).single.total, 50000);
    },
  );
  test(
    'decline needs a reason; resolved purchase cannot be reversed',
    () async {
      final id = await purchase();
      await expectLater(repository.respond(id, false), throwsFormatException);
      await repository.respond(id, false, reason: 'Bonus should be 90000');
      expect(
        (await repository.purchases()).single.reason,
        'Bonus should be 90000',
      );
      await expectLater(repository.respond(id, true), throwsFormatException);
    },
  );
}
