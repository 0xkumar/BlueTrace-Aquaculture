import 'package:aqualedger_mobile/core/data/hatchery_join_repository.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late HatcheryJoinRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = HatcheryJoinRepository(demo: true);
  });

  test('application stays pending until an admin decision', () async {
    await repository.submit(
      hatcheryName: 'Coastal Hatchery',
      contactPerson: 'Ravi Kumar',
      mobile: '+91 98765 43210',
      location: 'Gudivada',
      fullAddress: 'Coastal Road',
      registrationNumber: 'AP-HAT-10',
      vannamei: true,
      tiger: false,
      notes: 'Vannamei available',
    );
    final pending = await repository.current();
    expect(pending?.status, 'PENDING');
    expect(pending?.hatcheryName, 'Coastal Hatchery');

    await repository.demoReview(true);
    expect((await repository.current())?.status, 'APPROVED');
    expect(
      (await DemoAppRepository().hatcheries()).first.companyName,
      'Coastal Hatchery',
    );
  });

  test(
    'rejection keeps reason and corrected submission becomes pending',
    () async {
      Future<void> submit(String registration) => repository.submit(
        hatcheryName: 'Blue Hatchery',
        contactPerson: 'Sita',
        mobile: '+91 90000 00000',
        location: 'Nellore',
        fullAddress: '',
        registrationNumber: registration,
        vannamei: true,
        tiger: false,
        notes: '',
      );
      await submit('');
      await repository.demoReview(false, note: 'Add the licence number.');
      expect(
        (await repository.current())?.reviewNote,
        'Add the licence number.',
      );
      await submit('LIC-202');
      final corrected = await repository.current();
      expect(corrected?.status, 'PENDING');
      expect(corrected?.reviewNote, isNull);
    },
  );

  test('required business identity is validated locally', () async {
    await expectLater(
      repository.submit(
        hatcheryName: '',
        contactPerson: '',
        mobile: '12',
        location: '',
        fullAddress: '',
        registrationNumber: '',
        vannamei: false,
        tiger: false,
        notes: '',
      ),
      throwsFormatException,
    );
  });
}
