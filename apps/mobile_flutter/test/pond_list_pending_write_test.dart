import 'dart:async';

import 'package:aqualedger_mobile/core/data/pond_list_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/shared_preferences');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(SharedPreferences.resetStatic);
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    SharedPreferences.resetStatic();
  });

  test(
    'reopening waits for the latest sort while account and filter writes remain independent',
    () async {
      final disk = <String, Object>{};
      final started = Completer<void>(), release = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getAll' || call.method == 'getAllWithParameters') {
          return Map<String, Object>.from(disk);
        }
        final args = Map<String, Object>.from(call.arguments as Map);
        if (args['value'] == 'doc') {
          started.complete();
          await release.future;
        }
        disk[args['key']! as String] = args['value']!;
        return true;
      });
      final a = PondListPreferences(accountId: 'a');
      final first = a.saveSort('doc');
      await started.future;
      final last = a.saveSort('pondName');
      final reopened = PondListPreferences(accountId: 'a').loadSort();
      await a.saveFilter('ready');
      await PondListPreferences(accountId: 'b').saveSort('pondName');
      expect(await a.loadFilter(), 'ready');
      release.complete();
      await Future.wait([first, last]);
      expect(await reopened, 'pondName');
      SharedPreferences.resetStatic();
      expect(await PondListPreferences(accountId: 'a').loadSort(), 'pondName');
    },
  );

  for (final history in [false, true]) {
    test(
      'reopening ${history ? 'History' : 'Your Ponds'} waits for the latest filter on slow storage',
      () async {
        final disk = <String, Object>{};
        final firstStarted = Completer<void>();
        final releaseFirst = Completer<void>();
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'getAll':
            case 'getAllWithParameters':
              return Map<String, Object>.from(disk);
            case 'setString':
              final args = Map<String, Object>.from(call.arguments as Map);
              if (args['value'] == 'blocks') {
                firstStarted.complete();
                await releaseFirst.future;
              }
              disk[args['key']! as String] = args['value']!;
              return true;
            default:
              throw StateError(
                'Unexpected preference operation: ${call.method}',
              );
          }
        });
        PondListPreferences preferences(String account) => history
            ? PondListPreferences.history(accountId: account)
            : PondListPreferences(accountId: account);
        final original = preferences('farmer-a');
        expect(await original.loadFilter(), isNull);
        final first = original.saveFilter('blocks');
        await firstStarted.future;
        final latest = original.saveFilter('ready');
        final reopened = preferences('farmer-a').loadFilter();
        // Other accounts and pages must still work while this disk write waits.
        final otherAccount = preferences('farmer-b');
        await otherAccount.saveFilter('running');
        expect(await otherAccount.loadFilter(), 'running');
        final otherPage = history
            ? PondListPreferences(accountId: 'farmer-a')
            : PondListPreferences.history(accountId: 'farmer-a');
        await otherPage.saveFilter('all');
        expect(await otherPage.loadFilter(), 'all');
        releaseFirst.complete();
        await Future.wait([first, latest]);
        expect(await reopened, 'ready');
        // Clear the plugin cache as on restart, verifying the actual stored value.
        SharedPreferences.resetStatic();
        expect(await preferences('farmer-a').loadFilter(), 'ready');
      },
    );
  }

  for (final throwsError in [false, true]) {
    test(
      'a ${throwsError ? 'throwing' : 'rejected'} save does not block the next filter',
      () async {
        final disk = <String, Object>{};
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getAll' ||
              call.method == 'getAllWithParameters') {
            return Map<String, Object>.from(disk);
          }
          final args = Map<String, Object>.from(call.arguments as Map);
          if (args['value'] == 'blocks') {
            if (throwsError) {
              throw PlatformException(code: 'storage-unavailable');
            }
            return false;
          }
          disk[args['key']! as String] = args['value']!;
          return true;
        });
        final failed = PondListPreferences.history(
          accountId: 'farmer-a',
        ).saveFilter('blocks');
        final retry = PondListPreferences.history(
          accountId: 'farmer-a',
        ).saveFilter('ready');
        await expectLater(
          failed,
          throwsError ? throwsA(isA<PlatformException>()) : throwsStateError,
        );
        await retry;
        SharedPreferences.resetStatic();
        expect(
          await PondListPreferences.history(accountId: 'farmer-a').loadFilter(),
          'ready',
        );
      },
    );
  }
}
