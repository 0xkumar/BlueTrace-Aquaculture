import 'dart:async';

import 'package:aqualedger_mobile/app/route_access_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late String? userId;
  late Map<String, dynamic>? profile;
  Object? failure;
  late RouteAccessGuard guard;

  setUp(() {
    userId = 'owner-a';
    profile = {'status': 'ACTIVE', 'user_type': 'FARMER'};
    failure = null;
    guard = RouteAccessGuard(
      currentUserId: () => userId,
      loadProfile: (_) async {
        if (failure != null) throw failure!;
        return profile;
      },
    );
  });

  for (final error in <Object>[
    http.ClientException('Connection interrupted'),
    TimeoutException('Profile request timed out'),
    const PostgrestException(message: 'Service unavailable', code: '503'),
    const PostgrestException(
      message: 'Connection unavailable',
      code: 'PGRST000',
    ),
    AuthRetryableFetchException(
      message: 'Token refresh temporarily unavailable',
    ),
  ]) {
    test(
      'a verified workspace survives a temporary ${error.runtimeType}',
      () async {
        expect(await guard.activeRole(), 'FARMER');
        failure = error;
        // Router redirects to login only for a null role. A temporary failure
        // must retain the verified role instead of resetting the page to login.
        expect(await guard.activeRole(), 'FARMER');
        failure = null;
        profile = {'status': 'ACTIVE', 'user_type': 'TECHNICIAN'};
        expect(await guard.activeRole(), 'TECHNICIAN');
      },
    );
  }

  test(
    'a connection failure cannot grant access to an unverified user',
    () async {
      failure = http.ClientException('Offline');
      expect(await guard.activeRole(), isNull);
    },
  );

  test(
    'a cached technician role remains restricted during a network failure',
    () async {
      profile = {'status': 'ACTIVE', 'user_type': 'TECHNICIAN'};
      expect(await guard.activeRole(), 'TECHNICIAN');
      failure = TimeoutException('Offline');
      expect(await guard.activeRole(), 'TECHNICIAN');
    },
  );

  for (final deniedProfile in <Map<String, dynamic>?>[
    null,
    {'status': 'SUSPENDED', 'user_type': 'FARMER'},
    {'status': 'ACTIVE', 'user_type': null},
  ]) {
    test(
      'a missing, inactive or invalid profile clears verified access: $deniedProfile',
      () async {
        expect(await guard.activeRole(), 'FARMER');
        profile = deniedProfile;
        expect(await guard.activeRole(), isNull);
        failure = TimeoutException('Offline');
        expect(await guard.activeRole(), isNull);
      },
    );
  }

  for (final error in <Object>[
    const PostgrestException(message: 'Permission denied', code: '42501'),
    const PostgrestException(message: 'Invalid JWT', code: 'PGRST301'),
    const AuthException('Session expired', statusCode: '401'),
    StateError('Unexpected response'),
  ]) {
    test(
      'authorization and unexpected errors clear cached access: ${error.runtimeType}',
      () async {
        expect(await guard.activeRole(), 'FARMER');
        failure = error;
        expect(await guard.activeRole(), isNull);
        failure = TimeoutException('Offline');
        expect(await guard.activeRole(), isNull);
      },
    );
  }

  test(
    'account switches cannot reuse another account’s verified role',
    () async {
      expect(await guard.activeRole(), 'FARMER');
      userId = 'owner-b';
      failure = http.ClientException('Offline');
      expect(await guard.activeRole(), isNull);
    },
  );

  test(
    'signing out discards access even if the same account returns offline',
    () async {
      expect(await guard.activeRole(), 'FARMER');
      userId = null;
      expect(await guard.activeRole(), isNull);
      userId = 'owner-a';
      failure = http.ClientException('Offline');
      expect(await guard.activeRole(), isNull);
    },
  );

  test(
    'clearing after an account change invalidates an in-flight profile',
    () async {
      final pending = Completer<Map<String, dynamic>?>();
      var offline = false;
      guard = RouteAccessGuard(
        currentUserId: () => userId,
        loadProfile: (_) async {
          if (offline) throw http.ClientException('Offline');
          return pending.future;
        },
      );
      final oldRequest = guard.activeRole();
      guard.clear();
      pending.complete(profile);
      expect(await oldRequest, isNull);
      offline = true;
      expect(await guard.activeRole(), isNull);
    },
  );

  test('a late response cannot override a newer access denial', () async {
    final pending = Completer<Map<String, dynamic>?>();
    var calls = 0;
    guard = RouteAccessGuard(
      currentUserId: () => userId,
      loadProfile: (_) async => ++calls == 1 ? pending.future : null,
    );
    final oldRequest = guard.activeRole();
    expect(await guard.activeRole(), isNull);
    pending.complete(profile);
    expect(await oldRequest, isNull);
  });
}
