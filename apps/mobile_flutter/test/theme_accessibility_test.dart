import 'package:flutter_test/flutter_test.dart';
import 'package:aqualedger_mobile/app/theme.dart';

void main() {
  test('primary filled buttons meet 48 logical pixel target', () {
    final style = AquaTheme.light.filledButtonTheme.style!;
    expect(style.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(48));
  });
  test('danger color is distinct from success', () {
    expect(AquaColors.danger, isNot(AquaColors.success));
  });
}
