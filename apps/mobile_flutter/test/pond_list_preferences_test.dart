import 'package:aqualedger_mobile/core/data/pond_list_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Primary layout persists per account and rejects corrupt layouts',
    () async {
      final preferences = PondListPreferences(accountId: 'one');
      for (final layout in PondListPreferences.primaryLayouts) {
        await preferences.savePrimaryLayout(layout);
        expect(
          await PondListPreferences(accountId: 'one').loadPrimaryLayout(),
          layout,
        );
      }
      expect(
        await PondListPreferences(accountId: 'two').loadPrimaryLayout(),
        isNull,
      );
      expect(
        await PondListPreferences.history(accountId: 'one').loadPrimaryLayout(),
        isNull,
      );
      expect(
        () => preferences.savePrimaryLayout('running,all'),
        throwsArgumentError,
      );
      final disk = await SharedPreferences.getInstance();
      await disk.setString(
        'aqualedger.your-ponds.primary-layout.v1:one',
        'invalid',
      );
      expect(await preferences.loadPrimaryLayout(), isNull);
    },
  );

  test(
    'Fixed primary layouts accept every optional third view and legacy restore',
    () async {
      final preferences = PondListPreferences(accountId: 'one');
      for (final third in ['starred', 'preparation', 'ready', 'blocks']) {
        final layout = 'all,running,$third';
        expect(PondListPreferences.primaryLayouts, contains(layout));
        await preferences.savePrimaryLayout(layout);
        expect(
          await PondListPreferences(accountId: 'one').loadPrimaryLayout(),
          layout,
        );
      }
      for (final legacy in [
        'running,ready,all',
        'running,preparation,all',
        'running,preparation,ready',
      ]) {
        expect(PondListPreferences.primaryLayouts, contains(legacy));
      }
      for (final invalid in [
        'running,all,starred',
        'all,running,all',
        'all,ready,starred',
      ]) {
        expect(
          () => preferences.savePrimaryLayout(invalid),
          throwsArgumentError,
        );
      }
    },
  );

  test(
    'Tab position and selected block persist per account and page',
    () async {
      final preferences = PondListPreferences(accountId: 'one');
      await preferences.saveTabSlot(1);
      await preferences.saveBlock('east');
      final reopened = PondListPreferences(accountId: 'one');
      expect(await reopened.loadTabSlot(), 1);
      expect(await reopened.loadBlock(), 'east');
      expect(await PondListPreferences(accountId: 'two').loadTabSlot(), isNull);
      expect(
        await PondListPreferences.history(accountId: 'one').loadBlock(),
        isNull,
      );
      await preferences.saveBlock(null);
      expect(await reopened.loadBlock(), isNull);
      expect(() => preferences.saveTabSlot(3), throwsArgumentError);
      final disk = await SharedPreferences.getInstance();
      await disk.setString('aqualedger.your-ponds.tab-slot.v1:one', 'invalid');
      expect(await reopened.loadTabSlot(), isNull);
      await Future.wait([
        preferences.saveTabSlot(0),
        preferences.saveTabSlot(2),
      ]);
      expect(await reopened.loadTabSlot(), 2);
    },
  );

  test(
    'sort persists per account without replacing filters or History preferences',
    () async {
      final a = PondListPreferences(accountId: 'a'),
          b = PondListPreferences(accountId: 'b');
      await a.saveFilter('running');
      await a.saveSort('pondName');
      expect(await PondListPreferences(accountId: 'a').loadSort(), 'pondName');
      expect(await a.loadFilter(), 'running');
      expect(await b.loadSort(), isNull);
      expect(
        await PondListPreferences.history(accountId: 'a').loadSort(),
        isNull,
      );
      await b.saveSort('doc');
      expect(await a.loadSort(), 'pondName');
      await Future.wait([
        a.saveSort('doc'),
        a.saveSort('pondName'),
        a.saveSort('doc'),
      ]);
      expect(await PondListPreferences(accountId: 'a').loadSort(), 'doc');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.your-ponds.sort.v1:a', 'bad-sort');
      expect(await a.loadSort(), isNull);
      expect(() => a.saveSort('bad-sort'), throwsArgumentError);
    },
  );

  test('the latest filter survives reopening for all six views', () async {
    final preferences = PondListPreferences(accountId: 'farmer-a');
    expect(await preferences.loadFilter(), isNull);
    for (final value in PondListPreferences.filters) {
      await preferences.saveFilter(value);
      expect(
        await PondListPreferences(accountId: 'farmer-a').loadFilter(),
        value,
      );
    }
    await Future.wait([
      preferences.saveFilter('blocks'),
      preferences.saveFilter('ready'),
      preferences.saveFilter('running'),
    ]);
    expect(
      await PondListPreferences(accountId: 'farmer-a').loadFilter(),
      'running',
    );
  });

  test('filter preferences are isolated between signed-in accounts', () async {
    final a = PondListPreferences(accountId: 'farmer-a');
    final b = PondListPreferences(accountId: 'farmer-b');
    await a.saveFilter('blocks');
    expect(await b.loadFilter(), isNull);
    await b.saveFilter('ready');
    expect(await a.loadFilter(), 'blocks');
    expect(await b.loadFilter(), 'ready');
  });

  test('history remembers its filters independently of Your Ponds', () async {
    final ponds = PondListPreferences(accountId: 'farmer-a');
    final history = PondListPreferences.history(accountId: 'farmer-a');
    await ponds.saveFilter('starred');
    expect(await history.loadFilter(), isNull);
    for (final value in PondListPreferences.historyFilters) {
      await history.saveFilter(value);
      expect(
        await PondListPreferences.history(accountId: 'farmer-a').loadFilter(),
        value,
      );
      expect(await ponds.loadFilter(), 'starred');
    }
    await Future.wait([
      history.saveFilter('running'),
      history.saveFilter('blocks'),
    ]);
    expect(await history.loadFilter(), 'blocks');
    final other = PondListPreferences.history(accountId: 'farmer-b');
    expect(await other.loadFilter(), isNull);
    await other.saveFilter('ready');
    expect(await history.loadFilter(), 'blocks');
    expect(await other.loadFilter(), 'ready');
  });

  test(
    'History ignores its previous Blocks default and remembers subsequent selections',
    () async {
      SharedPreferences.setMockInitialValues({
        'aqualedger.pond-history.filter.v1:farmer-a': 'blocks',
      });
      final history = PondListPreferences.history(accountId: 'farmer-a');
      expect(await history.loadFilter(), isNull);
      await history.saveFilter('ready');
      expect(
        await PondListPreferences.history(accountId: 'farmer-a').loadFilter(),
        'ready',
      );
      final disk = await SharedPreferences.getInstance();
      expect(
        disk.getString('aqualedger.pond-history.filter.v2:farmer-a'),
        'ready',
      );
      expect(
        disk.getString('aqualedger.pond-history.filter.v1:farmer-a'),
        'blocks',
      );
    },
  );

  test('history rejects unavailable and corrupt saved filters', () async {
    final prefs = await SharedPreferences.getInstance();
    final history = PondListPreferences.history(accountId: 'farmer-a');
    for (final invalid in ['starred', 'obsolete']) {
      await prefs.setString(
        'aqualedger.pond-history.filter.v2:farmer-a',
        invalid,
      );
      expect(await history.loadFilter(), isNull);
      expect(() => history.saveFilter(invalid), throwsArgumentError);
    }
    await history.saveFilter('blocks');
    expect(await history.loadFilter(), 'blocks');
  });

  test(
    'demo phones have separate filters and writes retain their account',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919811111101',
      );
      final a = PondListPreferences();
      await a.saveFilter('blocks');
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919811111102',
      );
      final b = PondListPreferences();
      expect(await b.loadFilter(), isNull);
      await b.saveFilter('running');
      await a.saveFilter('starred');
      expect(await b.loadFilter(), 'running');
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919811111101',
      );
      expect(await PondListPreferences().loadFilter(), 'starred');
    },
  );

  test(
    'unknown stored filters fall back without accepting invalid writes',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.your-ponds.filter.v1:farmer-a',
        'crops',
      );
      final preferences = PondListPreferences(accountId: 'farmer-a');
      expect(await preferences.loadFilter(), isNull);
      expect(() => preferences.saveFilter('obsolete'), throwsArgumentError);
      expect(() => preferences.saveFilter('crops'), throwsArgumentError);
      await preferences.saveFilter('all');
      expect(await preferences.loadFilter(), 'all');
    },
  );
}
