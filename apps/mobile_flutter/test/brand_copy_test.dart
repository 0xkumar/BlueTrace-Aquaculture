import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/features/auth/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('BlueTrace welcome fits a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(theme: AquaTheme.light, home: const LoginScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome to BlueTrace'), findsOneWidget);
    expect(find.textContaining('AquaLedger'), findsNothing);
    expect(find.text('Send OTP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
