import 'package:aqualedger_mobile/core/data/farm_local_data.dart';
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
  for (final throwsError in [false, true]) {
    test(
      'disk cleanup ${throwsError ? 'exception' : 'rejection'} reloads cache and retries missing deletes',
      () async {
        final disk = <String, Object>{};
        var failRemove = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getAll' ||
              call.method == 'getAllWithParameters') {
            return Map<String, Object>.from(disk);
          }
          final args = Map<String, Object>.from(call.arguments as Map);
          final key = args['key'] as String;
          if (call.method == 'remove') {
            if (failRemove) {
              failRemove = false;
              if (throwsError) {
                throw PlatformException(code: 'storage-unavailable');
              }
              return false;
            }
            disk.remove(key);
            return true;
          }
          disk[key] = args['value']!;
          return true;
        });
        final prefs = await SharedPreferences.getInstance();
        const key = 'aqualedger.store-brands.local.v1:owner:farm:old';
        await prefs.setStringList(key, ['Old feed']);
        await prefs.setStringList(
          'aqualedger.store-brands.local.v1:owner:farm:other',
          ['Keep feed'],
        );
        failRemove = true;
        Future<void> clear() => FarmLocalData.clear(
          farms: {'old'},
          replacement: 'fresh',
          accounts: {'owner'},
        );
        await expectLater(
          clear(),
          throwsA(
            throwsError ? isA<PlatformException>() : isA<FormatException>(),
          ),
        );
        // A failed disk remove must not disappear only from the optimistic cache.
        expect(prefs.getStringList(key), ['Old feed']);
        expect(
          prefs.getStringList(FarmLocalData.resetFarmsKey),
          contains('old'),
        );
        await clear();
        SharedPreferences.resetStatic();
        final reopened = await SharedPreferences.getInstance();
        expect(reopened.containsKey(key), isFalse);
        expect(
          reopened.getStringList(
            'aqualedger.store-brands.local.v1:owner:farm:other',
          ),
          ['Keep feed'],
        );
      },
    );
  }
}
