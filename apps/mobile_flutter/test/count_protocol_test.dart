import 'package:flutter_test/flutter_test.dart';
import 'package:aqualedger_mobile/core/domain/count_protocol.dart';
import 'package:aqualedger_mobile/core/models/models.dart';

void main() {
  test('sampling count fits the database precision before saving', () {
    expect(PondCountProtocol.parseSampleCount(' 85.25 '), 85.25);
    for (final raw in ['0', '0.001', '1.234', '100000000', 'NaN']) {
      expect(
        () => PondCountProtocol.parseSampleCount(raw),
        throwsFormatException,
      );
    }
    expect(
      () => PondCountProtocol.validateSampleCount(0.004),
      throwsFormatException,
    );
  });

  test('unstocked ponds never show a missing-count warning', () {
    final status = PondCountProtocol.status(
      doc: 0,
      stocked: false,
      latestCount: null,
      countAgeDays: null,
    );
    expect(status, DataStatus.unstocked);
    expect(PondCountProtocol.needsAttention(status), isFalse);
  });

  test('count is not requested through DOC 30', () {
    for (final doc in [0, 1, 15, 29, 30]) {
      final status = PondCountProtocol.status(
        doc: doc,
        latestCount: null,
        countAgeDays: null,
      );
      expect(status, DataStatus.countNotDue);
      expect(PondCountProtocol.needsAttention(status), isFalse);
    }
  });

  test('missing count is optional from DOC 31 through DOC 45', () {
    for (final doc in [31, 44, 45]) {
      final status = PondCountProtocol.status(
        doc: doc,
        latestCount: null,
        countAgeDays: null,
      );
      expect(status, DataStatus.countOptional);
      expect(PondCountProtocol.needsAttention(status), isFalse);
    }
  });

  test('missing count requires attention from DOC 46', () {
    for (final doc in [46, 60]) {
      final status = PondCountProtocol.status(
        doc: doc,
        latestCount: null,
        countAgeDays: null,
      );
      expect(status, DataStatus.missing);
      expect(PondCountProtocol.needsAttention(status), isTrue);
    }
  });

  test('stale count stays optional before DOC 46 and is due afterward', () {
    expect(
      PondCountProtocol.status(doc: 45, latestCount: 60, countAgeDays: 20),
      DataStatus.countOptional,
    );
    expect(
      PondCountProtocol.status(doc: 46, latestCount: 60, countAgeDays: 20),
      DataStatus.stale,
    );
  });

  test('fresh voluntary count can support estimates before DOC 46', () {
    expect(
      PondCountProtocol.status(doc: 20, latestCount: 80, countAgeDays: 2),
      DataStatus.good,
    );
    expect(
      PondCountProtocol.status(doc: 35, latestCount: 70, countAgeDays: 2),
      DataStatus.good,
    );
  });
}
