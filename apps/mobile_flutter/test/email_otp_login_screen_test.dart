import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/auth/email_otp_controller.dart';
import 'package:aqualedger_mobile/features/auth/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _EmailGateway implements EmailOtpGateway {
  final sent = <String>[];
  final verified = <({String email, String token})>[];
  Object? sendError, verifyError;
  Completer<void>? pendingSend;

  @override
  Future<void> sendCode(String email) async {
    sent.add(email);
    if (pendingSend != null) await pendingSend!.future;
    if (sendError != null) throw sendError!;
  }

  @override
  Future<void> verifyCode(String email, String token) async {
    verified.add((email: email, token: token));
    if (verifyError != null) throw verifyError!;
  }
}

class _LoginHarness {
  _LoginHarness({Duration resendDelay = const Duration(seconds: 3)}) {
    controller = EmailOtpController(
      gateway: gateway,
      now: () => now,
      resendDelay: resendDelay,
    );
  }

  final gateway = _EmailGateway();
  late final EmailOtpController controller;
  DateTime now = DateTime.utc(2026, 10, 27, 10);
  int authenticated = 0;
  Object? authenticationError;
  Completer<void>? pendingAuthentication;

  Future<void> onAuthenticated() async {
    authenticated++;
    if (pendingAuthentication != null) await pendingAuthentication!.future;
    if (authenticationError != null) throw authenticationError!;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    await tester.pump();
  }
}

Finder control(String name) => find.byKey(ValueKey(name));

Future<_LoginHarness> _mountLogin(
  WidgetTester tester, {
  _LoginHarness? harness,
  Stream<AuthState>? authStates,
  double width = 390,
  double height = 844,
  double scale = 1,
  GlobalKey? captureKey,
  bool showStartup = false,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final state = harness ?? _LoginHarness();
  await tester.pumpWidget(
    MaterialApp(
      theme: AquaTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: RepaintBoundary(
        key: captureKey,
        child: LoginScreen(
          emailOtpController: state.controller,
          onAuthenticated: state.onAuthenticated,
          authStateChanges: authStates,
          showStartup: showStartup,
        ),
      ),
    ),
  );
  if (showStartup) {
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
  return state;
}

Future<void> _loadPreviewFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final font = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      font.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
            ).readAsBytes(),
          ),
        ),
      );
    }
    await font.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(
      Future.value(
        ByteData.sublistView(
          await File(
            '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ).readAsBytes(),
        ),
      ),
    );
    await icons.load();
  });
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _sendEmail(
  WidgetTester tester, [
  String email = 'Farmer.Example@Email.COM',
]) async {
  await tester.enterText(control('email-address'), email);
  await _tap(tester, control('email-send-code'));
}

Session _session() => Session(
  accessToken: 'test-session-token',
  tokenType: 'bearer',
  user: const User(
    id: 'test-email-user',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    email: 'farmer@example.com',
    createdAt: '2026-10-27T10:00:00Z',
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('startup introduces Blue Trace before showing sign-in', (
    tester,
  ) async {
    final harness = await _mountLogin(tester, showStartup: true);
    expect(find.text('Blue Trace'), findsOneWidget);
    expect(find.text('Shrimp Pond Management App'), findsNothing);
    expect(
      tester.widget<Scaffold>(control('bluetrace-startup')).backgroundColor,
      AquaColors.brand,
    );
    final title = tester.widget<Text>(find.text('Blue Trace'));
    expect(title.style?.color, Colors.white);
    expect(title.textAlign, TextAlign.center);
    expect(find.text('SECURE ACCOUNT ACCESS'), findsNothing);
    expect(control('email-address'), findsNothing);
    expect(find.text('Continue with Google'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1199));
    expect(find.text('Blue Trace'), findsOneWidget);
    expect(control('email-address'), findsNothing);
    expect(harness.authenticated, 0);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 225));
    expect(control('email-address'), findsOneWidget);
    final signInFade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: control('email-address'),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(signInFade.opacity.value, greaterThan(0));
    expect(signInFade.opacity.value, lessThan(1));
    await tester.pumpAndSettle();
    expect(find.text('Blue Trace'), findsNothing);
    expect(control('email-address'), findsOneWidget);
    expect(harness.authenticated, 0);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets(
    'restored session keeps startup visible while opening the workspace',
    (tester) async {
      final states = StreamController<AuthState>.broadcast(sync: true);
      final harness = _LoginHarness()
        ..pendingAuthentication = Completer<void>();
      await _mountLogin(
        tester,
        harness: harness,
        authStates: states.stream,
        showStartup: true,
      );
      states.add(AuthState(AuthChangeEvent.initialSession, _session()));
      states.add(AuthState(AuthChangeEvent.signedIn, _session()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1199));
      expect(harness.authenticated, 0);
      expect(find.text('Blue Trace'), findsOneWidget);
      expect(control('email-address'), findsNothing);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(harness.authenticated, 1);
      expect(find.text('Blue Trace'), findsOneWidget);
      expect(control('email-address'), findsNothing);
      expect(control('email-open-workspace'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Blue Trace'), findsOneWidget);
      expect(harness.authenticated, 1);

      harness.pendingAuthentication!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Blue Trace'), findsOneWidget);
      expect(find.text('SECURE ACCOUNT ACCESS'), findsNothing);
      expect(control('email-address'), findsNothing);
      expect(control('email-open-workspace'), findsNothing);
      expect(harness.gateway.sent, isEmpty);
      expect(harness.gateway.verified, isEmpty);
      await harness.close(tester);
      await states.close();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('restored session can retry a failed workspace load', (
    tester,
  ) async {
    final states = StreamController<AuthState>.broadcast(sync: true);
    final harness = _LoginHarness()
      ..authenticationError = StateError('Workspace unavailable');
    await _mountLogin(
      tester,
      harness: harness,
      authStates: states.stream,
      showStartup: true,
    );
    states.add(AuthState(AuthChangeEvent.initialSession, _session()));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(harness.authenticated, 1);
    expect(find.text('Blue Trace'), findsNothing);
    expect(control('email-address'), findsNothing);
    expect(control('email-otp-code'), findsNothing);
    expect(control('email-open-workspace'), findsOneWidget);
    expect(
      tester
          .widget<ButtonStyleButton>(control('email-open-workspace'))
          .onPressed,
      isNotNull,
    );

    harness.authenticationError = null;
    await _tap(tester, control('email-open-workspace'));
    expect(harness.authenticated, 2);
    expect(harness.gateway.sent, isEmpty);
    expect(harness.gateway.verified, isEmpty);
    await harness.close(tester);
    await states.close();
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposed startup cannot open a workspace after its delay', (
    tester,
  ) async {
    final states = StreamController<AuthState>.broadcast(sync: true);
    final harness = await _mountLogin(
      tester,
      authStates: states.stream,
      showStartup: true,
    );
    states.add(AuthState(AuthChangeEvent.initialSession, _session()));
    await tester.pump(const Duration(milliseconds: 400));
    await harness.close(tester);
    states.add(AuthState(AuthChangeEvent.signedIn, _session()));
    await tester.pump(const Duration(seconds: 2));
    expect(harness.authenticated, 0);
    await states.close();
    expect(tester.takeException(), isNull);
  });

  testWidgets('startup text stays on screen with large text on a small phone', (
    tester,
  ) async {
    final harness = await _mountLogin(
      tester,
      width: 320,
      height: 568,
      scale: 1.8,
      showStartup: true,
    );
    final bounds = tester.getRect(find.text('Blue Trace'));
    expect(bounds.left, greaterThanOrEqualTo(0));
    expect(bounds.top, greaterThanOrEqualTo(0));
    expect(bounds.right, lessThanOrEqualTo(320));
    expect(bounds.bottom, lessThanOrEqualTo(568));
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets('email code signs in using the normalized captured address', (
    tester,
  ) async {
    final harness = await _mountLogin(tester);
    await _sendEmail(tester, '  Farmer.Example@Email.COM  ');
    expect(harness.gateway.sent, ['farmer.example@email.com']);
    expect(control('email-address'), findsNothing);
    expect(control('email-otp-code'), findsOneWidget);
    expect(find.text('farmer.example@email.com'), findsOneWidget);
    expect(find.textContaining('any device'), findsOneWidget);
    expect(
      find.textContaining('Open the newest email on this device'),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('demo-data-notice')), findsNothing);

    await tester.enterText(control('email-otp-code'), '123456');
    await _tap(tester, control('email-verify-code'));
    expect(harness.gateway.verified, [
      (email: 'farmer.example@email.com', token: '123456'),
    ]);
    expect(harness.authenticated, 1);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  for (final code in ['12345678', '1234567890']) {
    testWidgets('${code.length}-digit email codes remain usable', (
      tester,
    ) async {
      final harness = await _mountLogin(tester);
      await _sendEmail(tester);
      await tester.enterText(control('email-otp-code'), code);
      await _tap(tester, control('email-verify-code'));
      expect(harness.gateway.verified.single.token, code);
      expect(harness.authenticated, 1);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    });
  }

  testWidgets(
    'numeric input filters pasted text and rejects incomplete codes',
    (tester) async {
      final harness = await _mountLogin(tester);
      await _sendEmail(tester);
      await tester.enterText(control('email-otp-code'), 'a1b2c3d4e5');
      expect(
        tester.widget<TextField>(control('email-otp-code')).controller!.text,
        '12345',
      );
      await _tap(tester, control('email-verify-code'));
      expect(harness.gateway.verified, isEmpty);
      expect(harness.authenticated, 0);
      expect(control('email-otp-code'), findsOneWidget);
      await tester.enterText(
        control('email-otp-code'),
        '1a2b3c4d5e6f7g8h9i0j1',
      );
      expect(
        tester.widget<TextField>(control('email-otp-code')).controller!.text,
        '1234567890',
      );
      await _tap(tester, control('email-verify-code'));
      expect(harness.gateway.verified.single.token, '1234567890');
      expect(harness.authenticated, 1);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets('invalid email stays editable without sending a request', (
    tester,
  ) async {
    final harness = await _mountLogin(tester);
    await _sendEmail(tester, 'farmer@');
    expect(harness.gateway.sent, isEmpty);
    expect(control('email-address'), findsOneWidget);
    expect(control('email-otp-code'), findsNothing);
    expect(find.textContaining('valid email'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await harness.close(tester);
  });

  testWidgets(
    'expired code keeps verification open and accepts a later retry',
    (tester) async {
      final harness = await _mountLogin(tester);
      await _sendEmail(tester);
      harness.gateway.verifyError = const AuthException(
        'Token has expired or is invalid',
        statusCode: '403',
        code: 'otp_expired',
      );
      await tester.enterText(control('email-otp-code'), '123456');
      await _tap(tester, control('email-verify-code'));
      expect(harness.authenticated, 0);
      expect(control('email-otp-code'), findsOneWidget);
      expect(
        find.textContaining(RegExp('expired|invalid', caseSensitive: false)),
        findsWidgets,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(control('email-verify-code'))
            .onPressed,
        isNotNull,
      );
      harness.gateway.verifyError = null;
      await tester.enterText(control('email-otp-code'), '654321');
      await _tap(tester, control('email-verify-code'));
      expect(harness.gateway.verified.map((call) => call.email), [
        'farmer.example@email.com',
        'farmer.example@email.com',
      ]);
      expect(harness.authenticated, 1);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets(
    'resend waits for cooldown and clears the previously typed code',
    (tester) async {
      final harness = await _mountLogin(tester);
      await _sendEmail(tester);
      await tester.enterText(control('email-otp-code'), '123456');
      expect(
        tester
            .widget<ButtonStyleButton>(control('email-resend-code'))
            .onPressed,
        isNull,
      );
      expect(harness.gateway.sent, hasLength(1));
      harness.now = harness.now.add(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ButtonStyleButton>(control('email-resend-code'))
            .onPressed,
        isNotNull,
      );
      await _tap(tester, control('email-resend-code'));
      expect(harness.gateway.sent, [
        'farmer.example@email.com',
        'farmer.example@email.com',
      ]);
      expect(
        tester.widget<TextField>(control('email-otp-code')).controller!.text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets(
    'changing email clears old verification state before a new send',
    (tester) async {
      final harness = await _mountLogin(tester);
      await _sendEmail(tester);
      await tester.enterText(control('email-otp-code'), '123456');
      await _tap(tester, control('email-change-address'));
      expect(control('email-address'), findsOneWidget);
      expect(control('email-otp-code'), findsNothing);
      expect(harness.controller.sentEmail, isNull);
      expect(harness.controller.error, isNull);
      await _sendEmail(tester, 'Other.Farmer@Email.COM');
      expect(
        tester.widget<TextField>(control('email-otp-code')).controller!.text,
        isEmpty,
      );
      await tester.enterText(control('email-otp-code'), '654321');
      await _tap(tester, control('email-verify-code'));
      expect(harness.gateway.verified.single.email, 'other.farmer@email.com');
      expect(harness.authenticated, 1);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets(
    'Google and mobile alternatives remain available with email OTP',
    (tester) async {
      final harness = await _mountLogin(tester);
      expect(find.text('Continue with Google'), findsOneWidget);
      await _tap(
        tester,
        find.textContaining(RegExp(r'Use.*mobile.*OTP', caseSensitive: false)),
      );
      expect(find.widgetWithText(TextField, 'Mobile number'), findsOneWidget);
      expect(find.text('Send OTP'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      await _tap(
        tester,
        find.textContaining(RegExp(r'Use.*email', caseSensitive: false)),
      );
      expect(control('email-address'), findsOneWidget);
      expect(harness.gateway.sent, isEmpty);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets(
    'email verification stays usable above a keyboard on a narrow phone',
    (tester) async {
      final harness = await _mountLogin(
        tester,
        width: 320,
        height: 568,
        scale: 1.4,
      );
      await _sendEmail(tester, 'long.farmer.address@example.com');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.ensureVisible(control('email-otp-code'));
      await tester.enterText(control('email-otp-code'), '12345678');
      await _tap(tester, control('email-verify-code'));
      expect(harness.authenticated, 1);
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  testWidgets(
    'legacy sign-in events still continue without an email code request',
    (tester) async {
      final states = StreamController<AuthState>.broadcast(sync: true);
      final harness = _LoginHarness()
        ..pendingAuthentication = Completer<void>();
      await _mountLogin(tester, harness: harness, authStates: states.stream);
      states.add(const AuthState(AuthChangeEvent.initialSession, null));
      states.add(AuthState(AuthChangeEvent.tokenRefreshed, _session()));
      expect(harness.authenticated, 0);
      states.add(AuthState(AuthChangeEvent.signedIn, _session()));
      states.add(AuthState(AuthChangeEvent.initialSession, _session()));
      await tester.pump();
      expect(harness.authenticated, 1);
      expect(harness.gateway.sent, isEmpty);
      expect(harness.gateway.verified, isEmpty);
      harness.pendingAuthentication!.complete();
      await tester.pumpAndSettle();
      await harness.close(tester);
      await states.close();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'workspace retry reuses the verified session without another code',
    (tester) async {
      final harness = _LoginHarness()
        ..authenticationError = StateError('Workspace unavailable');
      await _mountLogin(tester, harness: harness);
      await _sendEmail(tester);
      await tester.enterText(control('email-otp-code'), '123456');
      await _tap(tester, control('email-verify-code'));
      expect(harness.authenticated, 1);
      expect(harness.gateway.verified, hasLength(1));
      expect(control('email-otp-code'), findsNothing);
      expect(control('email-open-workspace'), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(control('email-open-workspace'))
            .onPressed,
        isNotNull,
      );
      harness.authenticationError = null;
      await _tap(tester, control('email-open-workspace'));
      expect(harness.authenticated, 2);
      expect(harness.gateway.verified, hasLength(1));
      expect(harness.gateway.sent, hasLength(1));
      expect(tester.takeException(), isNull);
      await harness.close(tester);
    },
  );

  if (Platform.environment['BLUETRACE_CAPTURE_EMAIL_OTP'] == '1') {
    testWidgets('capture email code login screens', (tester) async {
      await _loadPreviewFonts(tester);
      for (final width in [390.0, 320.0]) {
        final key = GlobalKey();
        final harness = await _mountLogin(
          tester,
          width: width,
          height: 844,
          scale: width == 320 ? 1.4 : 1,
          captureKey: key,
          harness: _LoginHarness(resendDelay: const Duration(seconds: 60)),
        );
        Future<void> capture(String name) async {
          await tester.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final directory = Directory('/tmp/aqualedger-email-otp-previews')
              ..createSync(recursive: true);
            await File(
              '${directory.path}/$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await capture('email-entry-${width.toInt()}');
        await _sendEmail(tester, 'farmer@example.com');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.ensureVisible(control('email-code-recipient'));
        await tester.pumpAndSettle();
        await capture('email-code-${width.toInt()}');
        await harness.close(tester);
      }
      expect(tester.takeException(), isNull);
    });
  }

  if (Platform.environment['BLUETRACE_CAPTURE_STARTUP'] == '1') {
    testWidgets('capture Blue Trace startup screens', (tester) async {
      await _loadPreviewFonts(tester);
      for (final width in [390.0, 320.0]) {
        final key = GlobalKey();
        final harness = await _mountLogin(
          tester,
          width: width,
          height: 844,
          scale: width == 320 ? 1.8 : 1,
          captureKey: key,
          showStartup: true,
        );
        expect(find.text('Blue Trace'), findsOneWidget);
        expect(control('email-address'), findsNothing);
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('/tmp/bluetrace-startup-previews')
            ..createSync(recursive: true);
          await File(
            '${directory.path}/startup-${width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        await harness.close(tester);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('default demo login still uses its approved mobile OTP flow', (
    tester,
  ) async {
    var authenticated = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        home: LoginScreen(onAuthenticated: () async => authenticated++),
      ),
    );
    await tester.pumpAndSettle();
    expect(control('email-address'), findsNothing);
    expect(find.byKey(const ValueKey('demo-data-notice')), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Mobile number'),
      '9949323142',
    );
    await _tap(tester, find.text('Send OTP'));
    await tester.enterText(
      find.widgetWithText(TextField, '6-digit OTP'),
      '123456',
    );
    await _tap(tester, find.text('Verify & continue'));
    expect(authenticated, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('aqualedger.demo.account-phone.v1'),
      '+919949323142',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
