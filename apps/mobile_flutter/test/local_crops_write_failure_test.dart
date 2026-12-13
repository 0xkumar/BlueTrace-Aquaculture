import 'package:aqualedger_mobile/core/data/local_crops_repository.dart';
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
      'a ${throwsError ? 'throwing' : 'rejected'} crop write restores cache and allows retry',
      () async {
        final disk = <String, Object>{};
        var failNextWrite = true;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getAll' ||
              call.method == 'getAllWithParameters') {
            return Map<String, Object>.from(disk);
          }
          final args = Map<String, Object>.from(call.arguments as Map);
          final key = args['key']! as String;
          if (call.method == 'remove') {
            disk.remove(key);
            return true;
          }
          if (failNextWrite) {
            failNextWrite = false;
            if (throwsError) {
              throw PlatformException(code: 'storage-unavailable');
            }
            return false;
          }
          disk[key] = args['value']!;
          return true;
        });
        final repo = LocalCropsRepository(accountId: 'owner');
        await expectLater(repo.add('Coastal Crop'), throwsFormatException);
        expect(await repo.entries(), isEmpty);
        expect(await repo.add('Coastal Crop'), 'Coastal Crop');
        SharedPreferences.resetStatic();
        expect(
          (await LocalCropsRepository(
            accountId: 'owner',
          ).entries()).single.name,
          'Coastal Crop',
        );
      },
    );
  }
}
