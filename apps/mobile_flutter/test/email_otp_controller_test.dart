import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/core/auth/email_otp_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Gateway implements EmailOtpGateway {
  final sent = <String>[];
  final verified = <({String email, String token})>[];
  Future<void> Function(String email)? send;
  Future<void> Function(String email, String token)? verify;

  @override
  Future<void> sendCode(String email) async {
    sent.add(email);
    await send?.call(email);
  }

  @override
  Future<void> verifyCode(String email, String token) async {
    verified.add((email: email, token: token));
    await verify?.call(email, token);
  }
}

class _MemoryPkceStorage extends GotrueAsyncStorage {
  final values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => values[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async => values.remove(key);
}

EmailOtpController _controller(
  _Gateway gateway, {
  DateTime Function()? now,
  Duration delay = Duration.zero,
}) {
  final controller = EmailOtpController(
    gateway: gateway,
    now: now,
    resendDelay: delay,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  test(
    'request normalizes email and verification uses the captured address',
    () async {
      final gateway = _Gateway();
      final controller = _controller(gateway);
      expect(await controller.request('  Farmer+Pond@Example.com  '), isTrue);
      expect(gateway.sent, ['farmer+pond@example.com']);
      expect(controller.codeSent, isTrue);
      expect(controller.sentEmail, 'farmer+pond@example.com');
      expect(controller.canVerify, isTrue);
      expect(await controller.request('another@example.com'), isFalse);
      expect(gateway.sent, hasLength(1));
      expect(await controller.verify(' 12345678 '), isTrue);
      expect(gateway.verified.single, (
        email: 'farmer+pond@example.com',
        token: '12345678',
      ));
      expect(controller.verified, isTrue);
      expect(controller.canVerify, isFalse);
      expect(controller.canResend, isFalse);
      expect(await controller.verify('12345678'), isFalse);
      expect(await controller.resend(), isFalse);
      expect(gateway.verified, hasLength(1));
    },
  );

  test(
    'invalid email and missing code requests never reach the gateway',
    () async {
      final gateway = _Gateway();
      final controller = _controller(gateway);
      for (final address in [
        '',
        'farmer',
        'farmer@',
        'a b@example.com',
        'farmer@example',
      ]) {
        expect(await controller.request(address), isFalse);
        expect(controller.error, 'Enter a valid email address.');
      }
      expect(await controller.verify('123456'), isFalse);
      expect(controller.error, 'Request an email code first.');
      expect(gateway.sent, isEmpty);
      expect(gateway.verified, isEmpty);
    },
  );

  test(
    'only six through ten numeric digits are accepted and leading zeroes survive',
    () async {
      for (final token in ['012345', '01234567', '0123456789']) {
        final gateway = _Gateway();
        final controller = _controller(gateway);
        await controller.request('farmer@example.com');
        expect(await controller.verify(token), isTrue);
        expect(gateway.verified.single.token, token);
      }
      final gateway = _Gateway();
      final controller = _controller(gateway);
      await controller.request('farmer@example.com');
      for (final token in [
        '',
        '12345',
        '12345678901',
        '123 456',
        'abcdef',
        '12345x',
      ]) {
        expect(await controller.verify(token), isFalse);
        expect(controller.error, 'Enter the code from your email.');
      }
      expect(gateway.verified, isEmpty);
      expect(controller.canVerify, isTrue);
    },
  );

  testWidgets(
    'resend waits sixty seconds, notifies countdown and keeps the same email',
    (tester) async {
      var clock = DateTime.utc(2026, 10, 27, 12);
      final gateway = _Gateway();
      final controller = _controller(
        gateway,
        now: () => clock,
        delay: const Duration(seconds: 60),
      );
      var notifications = 0;
      controller.addListener(() => notifications++);
      expect(await controller.request('FARMER@example.com'), isTrue);
      expect(controller.resendSeconds, 60);
      expect(controller.canResend, isFalse);
      expect(await controller.resend(), isFalse);
      clock = clock.add(const Duration(seconds: 59, milliseconds: 600));
      await tester.pump(const Duration(seconds: 1));
      expect(controller.resendSeconds, 1);
      expect(controller.canResend, isFalse);
      clock = clock.add(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));
      expect(controller.resendSeconds, 0);
      expect(controller.canResend, isTrue);
      expect(notifications, greaterThan(3));
      expect(await controller.resend(), isTrue);
      expect(gateway.sent, ['farmer@example.com', 'farmer@example.com']);
      expect(controller.resendSeconds, 60);
      expect(controller.changeEmail(), isTrue);
      expect(controller.codeSent, isFalse);
    },
  );

  test(
    'duplicate send and verify calls are blocked while an operation is pending',
    () async {
      final send = Completer<void>();
      final verify = Completer<void>();
      final gateway = _Gateway()..send = (_) => send.future;
      final controller = _controller(gateway);
      final first = controller.request('farmer@example.com');
      expect(controller.sending, isTrue);
      expect(await controller.request('farmer@example.com'), isFalse);
      expect(await controller.verify('123456'), isFalse);
      expect(gateway.sent, hasLength(1));
      send.complete();
      expect(await first, isTrue);
      gateway.verify = (_, _) => verify.future;
      final signingIn = controller.verify('123456');
      expect(controller.verifying, isTrue);
      expect(controller.canResend, isFalse);
      expect(await controller.verify('123456'), isFalse);
      expect(await controller.resend(), isFalse);
      expect(controller.changeEmail(), isFalse);
      expect(controller.sentEmail, 'farmer@example.com');
      verify.complete();
      expect(await signingIn, isTrue);
      expect(gateway.verified, hasLength(1));
    },
  );

  test('changing email ignores a late previous send response', () async {
    final previous = Completer<void>();
    final gateway = _Gateway()
      ..send = (email) =>
          email.startsWith('first') ? previous.future : Future.value();
    final controller = _controller(gateway);
    final first = controller.request('first@example.com');
    expect(controller.changeEmail(), isTrue);
    expect(controller.codeSent, isFalse);
    expect(await controller.request('second@example.com'), isTrue);
    previous.complete();
    expect(await first, isFalse);
    expect(controller.sentEmail, 'second@example.com');
    expect(controller.sending, isFalse);
    expect(controller.error, isNull);
    expect(await controller.verify('123456'), isTrue);
    expect(gateway.verified.single.email, 'second@example.com');
  });

  test(
    'changing away and back cannot duplicate a pending request or bypass cooldown',
    () async {
      var clock = DateTime.utc(2026, 10, 27, 12);
      final pending = Completer<void>();
      final gateway = _Gateway()..send = (_) => pending.future;
      final controller = _controller(
        gateway,
        now: () => clock,
        delay: const Duration(seconds: 60),
      );
      final first = controller.request('farmer@example.com');
      controller.changeEmail();
      expect(await controller.request('farmer@example.com'), isFalse);
      expect(gateway.sent, hasLength(1));
      pending.complete();
      expect(await first, isFalse);
      expect(await controller.request('farmer@example.com'), isFalse);
      expect(gateway.sent, hasLength(1));
      clock = clock.add(const Duration(seconds: 60));
      expect(await controller.request('farmer@example.com'), isTrue);
      expect(gateway.sent, hasLength(2));
    },
  );

  test(
    'expired or invalid codes retain the email and allow retry without raw errors',
    () async {
      final gateway = _Gateway()
        ..verify = (_, _) async => throw const AuthException(
          'Invalid token 123456 for farmer@example.com',
          code: 'otp_expired',
        );
      final controller = _controller(gateway);
      await controller.request('farmer@example.com');
      expect(await controller.verify('123456'), isFalse);
      expect(
        controller.error,
        'The code is invalid or has expired. Check the latest email or request a new code.',
      );
      expect(controller.error, isNot(contains('123456')));
      expect(controller.error, isNot(contains('farmer@example.com')));
      expect(controller.sentEmail, 'farmer@example.com');
      expect(controller.canVerify, isTrue);
      gateway.verify = null;
      expect(await controller.verify('87654321'), isTrue);
      expect(gateway.verified, hasLength(2));
    },
  );

  test('rate limits and connection errors leave a safe retry state', () async {
    final gateway = _Gateway()
      ..send = (_) async => throw const AuthException(
        'sensitive details',
        code: 'over_email_send_rate_limit',
        statusCode: '429',
      );
    final controller = _controller(gateway);
    expect(await controller.request('farmer@example.com'), isFalse);
    expect(
      controller.error,
      'Too many sign-in emails were requested. Wait before trying again.',
    );
    expect(controller.busy, isFalse);
    gateway.send = null;
    expect(await controller.request('farmer@example.com'), isTrue);
    gateway.verify = (_, _) async =>
        throw StateError('private request details');
    expect(await controller.verify('123456'), isFalse);
    expect(
      controller.error,
      'Could not verify the code. Check your connection and try again.',
    );
    expect(controller.canVerify, isTrue);
    gateway.verify = (_, _) async => throw const AuthException(
      'verification limited',
      code: 'over_request_rate_limit',
      statusCode: '429',
    );
    expect(await controller.verify('123456'), isFalse);
    expect(
      controller.error,
      'Too many verification attempts. Wait before trying again.',
    );
    expect(controller.busy, isFalse);
  });

  test(
    'disposing ignores in-flight callbacks without notifying listeners',
    () async {
      final pending = Completer<void>();
      final gateway = _Gateway()..send = (_) => pending.future;
      final controller = EmailOtpController(gateway: gateway);
      var notifications = 0;
      controller.addListener(() => notifications++);
      final first = controller.request('farmer@example.com');
      final beforeDispose = notifications;
      controller.dispose();
      pending.complete();
      expect(await first, isFalse);
      expect(notifications, beforeDispose);
      expect(await controller.request('another@example.com'), isFalse);
    },
  );

  test(
    'SDK gateway preserves signup and verifies email OTP in an independent PKCE client',
    () async {
      final requests = <http.Request>[];
      final senderStorage = _MemoryPkceStorage();
      final receiverStorage = _MemoryPkceStorage();
      final httpClient = MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/otp')) {
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/verify')) {
          return http.Response(
            jsonEncode({
              'access_token': 'test-access-token',
              'refresh_token': 'test-refresh-token',
              'expires_in': 3600,
              'token_type': 'bearer',
              'user': {
                'id': 'existing-farmer-user',
                'email': 'farmer@example.com',
                'aud': 'authenticated',
                'created_at': '2026-10-27T10:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });
      SupabaseClient client(_MemoryPkceStorage storage) => SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: httpClient,
        authOptions: AuthClientOptions(
          autoRefreshToken: false,
          pkceAsyncStorage: storage,
        ),
      );
      final sender = client(senderStorage);
      final receiver = client(receiverStorage);
      addTearDown(sender.dispose);
      addTearDown(receiver.dispose);
      final sendingGateway = SupabaseEmailOtpGateway(
        sender,
        redirectTo: 'com.aqualedger.aqualedgermobile://login-callback/',
      );
      final receivingGateway = SupabaseEmailOtpGateway(receiver);
      await sendingGateway.sendCode('farmer@example.com');
      expect(senderStorage.values, isNotEmpty);
      expect(receiverStorage.values, isEmpty);
      final send = jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(send['email'], 'farmer@example.com');
      expect(send['create_user'], isTrue);
      expect(send['code_challenge'], isNotNull);
      expect(
        requests.single.url.queryParameters['redirect_to'],
        'com.aqualedger.aqualedgermobile://login-callback/',
      );
      await receivingGateway.verifyCode('farmer@example.com', '12345678');
      final verify = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.url.path, endsWith('/auth/v1/verify'));
      expect(verify['email'], 'farmer@example.com');
      expect(verify['token'], '12345678');
      expect(verify['type'], 'email');
      expect(verify.containsKey('phone'), isFalse);
      expect(verify.containsKey('code_verifier'), isFalse);
      expect(receiver.auth.currentUser?.id, 'existing-farmer-user');
      expect(receiver.auth.currentSession, isNotNull);
      expect(sender.auth.currentSession, isNull);
    },
  );
}
