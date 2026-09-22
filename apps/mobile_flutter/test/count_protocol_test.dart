import 'package:flutter_test/flutter_test.dart';
import 'package:aqualedger_mobile/core/domain/count_protocol.dart';
import 'package:aqualedger_mobile/core/models/models.dart';

void main() {
  test('unstocked ponds never show a missing-count warning', () {
    final status = PondCountProtocol.status(
      doc: 0,
      latestCount: null,
      countAgeDays: null,
    );
    expect(status, DataStatus.unstocked);
    expect(PondCountProtocol.needsAttention(status), isFalse);
  });

  test('count is not requested before DOC 30', () {
    for (final doc in [1, 15, 29]) {
      final status = PondCountProtocol.status(
        doc: doc,
        latestCount: null,
        countAgeDays: null,
      );
      expect(status, DataStatus.countNotDue);
      expect(PondCountProtocol.needsAttention(status), isFalse);
    }
  });

  test('missing count is optional from DOC 30 through DOC 44', () {
    for (final doc in [30, 31, 44]) {
      final status = PondCountProtocol.status(
        doc: doc,
        latestCount: null,
        countAgeDays: null,
      );
      expect(status, DataStatus.countOptional);
      expect(PondCountProtocol.needsAttention(status), isFalse);
    }
  });

  test('missing count requires attention from DOC 45', () {
    for (final doc in [45, 60]) {
      final status = PondCountProtocol.status(
        doc: doc,
        latestCount: null,
        countAgeDays: null,
      );
      expect(status, DataStatus.missing);
      expect(PondCountProtocol.needsAttention(status), isTrue);
    }
  });

  test('stale count stays optional before DOC 45 and is due afterward', () {
    expect(
      PondCountProtocol.status(doc: 44, latestCount: 60, countAgeDays: 20),
      DataStatus.countOptional,
    );
    expect(
      PondCountProtocol.status(doc: 45, latestCount: 60, countAgeDays: 20),
      DataStatus.stale,
    );
  });

  test('fresh voluntary count can support estimates before DOC 45', () {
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
