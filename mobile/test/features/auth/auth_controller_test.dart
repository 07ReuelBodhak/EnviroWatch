import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/features/auth/auth_controller.dart';
import 'package:envirowatch/features/auth/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.initialToken});

  String? _token;
  final _controller = StreamController<bool>.broadcast();
  bool signUpHasSession = true;
  bool signOutCalled = false;

  @override
  String? get accessToken => _token ?? initialToken;

  final String? initialToken;

  @override
  Stream<bool> get authStateChanges => _controller.stream;

  @override
  Future<String?> refreshSession() async => _token;

  @override
  Future<void> signIn({required String email, required String password}) async {
    _token = 'session-token';
    _controller.add(true);
  }

  @override
  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  }) async {
    if (signUpHasSession) {
      _token = 'session-token';
      _controller.add(true);
    }
    return AuthSignUpResult(hasSession: signUpHasSession);
  }

  @override
  Future<void> signOut() async {
    signOutCalled = true;
    _token = null;
    _controller.add(false);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  group('AuthController', () {
    test('cold start without session transitions to unauthenticated', () async {
      final repo = FakeAuthRepository();
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => repo.accessToken,
        refreshSession: repo.refreshSession,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final controller = AuthController(authRepository: repo, apiClient: api);

      await controller.initialize();
      expect(controller.status, AuthStatus.unauthenticated);

      controller.dispose();
      await repo.dispose();
    });

    test('signUp with session == null transitions to awaitingEmailConfirmation', () async {
      final repo = FakeAuthRepository()..signUpHasSession = false;
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => repo.accessToken,
        refreshSession: repo.refreshSession,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final controller = AuthController(authRepository: repo, apiClient: api);
      await controller.initialize();

      final ok = await controller.signUp(
        email: 'user@example.com',
        password: 'password123',
      );

      expect(ok, isTrue);
      expect(controller.status, AuthStatus.awaitingEmailConfirmation);
      expect(controller.pendingEmail, 'user@example.com');

      controller.returnToSignIn();
      expect(controller.status, AuthStatus.unauthenticated);

      controller.dispose();
      await repo.dispose();
    });

    test('404 RESOURCE_NOT_FOUND transitions to authenticatedNeedsProfile', () async {
      final repo = FakeAuthRepository();
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => repo.accessToken,
        refreshSession: repo.refreshSession,
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'RESOURCE_NOT_FOUND',
                'message': 'Profile missing',
                'details': {},
              },
            }),
            404,
          );
        }),
      );
      final controller = AuthController(authRepository: repo, apiClient: api);
      await controller.initialize();

      final ok = await controller.signIn(
        email: 'user@example.com',
        password: 'password123',
      );

      expect(ok, isTrue);
      expect(controller.status, AuthStatus.authenticatedNeedsProfile);

      controller.dispose();
      await repo.dispose();
    });

    test('200 profile transitions to authenticatedReady', () async {
      final repo = FakeAuthRepository(initialToken: 'existing-token');
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => repo.accessToken,
        refreshSession: repo.refreshSession,
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({'id': 'u1', 'username': 'eco_watch'}),
            200,
          );
        }),
      );
      final controller = AuthController(authRepository: repo, apiClient: api);

      await controller.initialize();

      expect(controller.status, AuthStatus.authenticatedReady);
      expect(controller.profile?.username, 'eco_watch');

      controller.dispose();
      await repo.dispose();
    });

    test('offline error transitions to profileCheckFailed without wiping session and retry recovers', () async {
      var failOffline = true;
      final repo = FakeAuthRepository(initialToken: 'existing-token');
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => repo.accessToken,
        refreshSession: repo.refreshSession,
        httpClient: MockClient((_) async {
          if (failOffline) {
            throw const SocketException('Offline');
          }
          return http.Response(
            jsonEncode({'id': 'u1', 'username': 'eco_watch'}),
            200,
          );
        }),
      );
      final controller = AuthController(authRepository: repo, apiClient: api);

      await controller.initialize();
      expect(controller.status, AuthStatus.profileCheckFailed);
      expect(repo.signOutCalled, isFalse);
      expect(repo.accessToken, 'existing-token');

      failOffline = false;
      await controller.retryProfileCheck();
      expect(controller.status, AuthStatus.authenticatedReady);
      expect(controller.profile?.username, 'eco_watch');

      controller.dispose();
      await repo.dispose();
    });
  });
}
