import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class EmailOtpGateway {
  Future<void> sendCode(String email);
  Future<void> verifyCode(String email, String token);
}

/// Uses the supplied client's normal authentication and session persistence.
class SupabaseEmailOtpGateway implements EmailOtpGateway {
  const SupabaseEmailOtpGateway(this.client, {this.redirectTo});

  final SupabaseClient client;
  final String? redirectTo;

  @override
  Future<void> sendCode(String email) =>
      client.auth.signInWithOtp(email: email, emailRedirectTo: redirectTo);

  @override
  Future<void> verifyCode(String email, String token) async {
    final response = await client.auth.verifyOTP(
      email: email,
      token: token,
      type: OtpType.email,
    );
    if (response.session == null) {
      throw const AuthException('Email verification did not create a session.');
    }
  }
}

class EmailOtpController extends ChangeNotifier {
  EmailOtpController({
    required this.gateway,
    DateTime Function()? now,
    Duration resendDelay = const Duration(seconds: 60),
  }) : assert(!resendDelay.isNegative),
       _now = now ?? DateTime.now,
       _resendDelay = resendDelay;

  final EmailOtpGateway gateway;
  final DateTime Function() _now;
  final Duration _resendDelay;
  final _resendAfter = <String, DateTime>{};
  final _pendingEmails = <String>{};
  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  String? _sentEmail;
  String? _error;
  bool _sending = false, _verifying = false, _verified = false;

  String? get sentEmail => _sentEmail;
  String? get error => _error;
  bool get codeSent => _sentEmail != null;
  bool get sending => _sending;
  bool get verifying => _verifying;
  bool get verified => _verified;
  bool get busy => sending || verifying;
  bool get canVerify => !_disposed && codeSent && !busy && !verified;
  bool get canResend =>
      !_disposed && codeSent && !busy && !verified && resendSeconds == 0;
  int get resendSeconds => _remaining(_sentEmail);

  int _remaining(String? email) {
    final deadline = _resendAfter[email];
    if (deadline == null) return 0;
    final milliseconds = deadline.difference(_now()).inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  bool _current(int generation) => !_disposed && generation == _generation;

  void _countDown() {
    _timer?.cancel();
    if (resendSeconds == 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed || !codeSent || resendSeconds == 0) timer.cancel();
      if (!_disposed) notifyListeners();
    });
  }

  Future<bool> request(String address) async {
    if (_disposed || busy || verified) return false;
    final email = address.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _error = 'Enter a valid email address.';
      notifyListeners();
      return false;
    }
    if (_sentEmail != null && email != _sentEmail) {
      _error =
          'Choose another email before requesting a code for that address.';
      notifyListeners();
      return false;
    }
    if (_pendingEmails.contains(email)) {
      _error = 'A code request for this email is still in progress.';
      notifyListeners();
      return false;
    }
    final remaining = _remaining(email);
    if (remaining > 0) {
      _error = 'Wait $remaining seconds before requesting another code.';
      notifyListeners();
      return false;
    }
    final generation = ++_generation;
    _sending = true;
    _pendingEmails.add(email);
    _error = null;
    notifyListeners();
    try {
      await gateway.sendCode(email);
      // Keep the per-address cooldown even if the user changed the input while
      // this request was in flight. Its late response cannot reopen code entry.
      if (!_disposed) _resendAfter[email] = _now().add(_resendDelay);
      if (!_current(generation)) return false;
      _sentEmail = email;
      _countDown();
      return true;
    } catch (exception) {
      if (!_current(generation)) return false;
      _error = _message(exception, verifying: false);
      return false;
    } finally {
      _pendingEmails.remove(email);
      if (_current(generation)) {
        _sending = false;
        notifyListeners();
      }
    }
  }

  Future<bool> resend() async {
    final email = _sentEmail;
    if (email == null) return false;
    return request(email);
  }

  Future<bool> verify(String code) async {
    if (_disposed || busy || verified) return false;
    final email = _sentEmail;
    if (email == null) {
      _error = 'Request an email code first.';
      notifyListeners();
      return false;
    }
    final token = code.trim();
    if (!RegExp(r'^[0-9]{6,10}$').hasMatch(token)) {
      _error = 'Enter the code from your email.';
      notifyListeners();
      return false;
    }
    final generation = _generation;
    _verifying = true;
    _error = null;
    notifyListeners();
    try {
      await gateway.verifyCode(email, token);
      if (!_current(generation)) return false;
      _verified = true;
      _timer?.cancel();
      return true;
    } catch (exception) {
      if (!_current(generation)) return false;
      _error = _message(exception, verifying: true);
      return false;
    } finally {
      if (_current(generation)) {
        _verifying = false;
        notifyListeners();
      }
    }
  }

  bool changeEmail() {
    // verifyOTP establishes the SDK session before its Future completes. Keep
    // the address fixed until that operation finishes, rather than presenting
    // another account's form while the first account signs in.
    if (_disposed || verifying) return false;
    ++_generation;
    _timer?.cancel();
    _sentEmail = null;
    _sending = false;
    _verified = false;
    _error = null;
    notifyListeners();
    return true;
  }

  String _message(Object exception, {required bool verifying}) {
    if (exception is AuthException) {
      final code = exception.code ?? '';
      final message = exception.message.toLowerCase();
      if (exception.statusCode == '429' ||
          code.contains('rate_limit') ||
          message.contains('rate limit') ||
          message.contains('too many requests')) {
        return verifying
            ? 'Too many verification attempts. Wait before trying again.'
            : 'Too many sign-in emails were requested. Wait before trying again.';
      }
      if (verifying &&
          (code == 'otp_expired' ||
              code == 'otp_disabled' ||
              message.contains('expired') ||
              message.contains('invalid') ||
              message.contains('token'))) {
        return 'The code is invalid or has expired. Check the latest email or request a new code.';
      }
    }
    return verifying
        ? 'Could not verify the code. Check your connection and try again.'
        : 'Could not send the sign-in code. Check your connection and try again.';
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _timer?.cancel();
    super.dispose();
  }
}
