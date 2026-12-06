import 'dart:async';
import 'dart:convert';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/auth/auth_controller.dart';
import 'package:envirowatch/features/auth/auth_repository.dart';
import 'package:envirowatch/features/profile/profile_controller.dart';
import 'package:envirowatch/features/profile/profile_setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _SignedInAuthRepository implements AuthRepository {
  final _stream = StreamController<bool>.broadcast();

  @override
  String? get accessToken => 'valid-token';

  @override
  Stream<bool> get authStateChanges => _stream.stream;

  @override
  Future<String?> refreshSession() async => 'valid-token';

  @override
  Future<void> signIn({required String email, required String password}) async {}

  @override
  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  }) async => const AuthSignUpResult(hasSession: true);

  @override
  Future<void> signOut() async {}

  Future<void> dispose() => _stream.close();
}

void main() {
  testWidgets('ProfileSetupScreen validates username and maps 409 REPORT_CONFLICT inline', (tester) async {
    final repo = _SignedInAuthRepository();
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      getAccessToken: () async => repo.accessToken,
      refreshSession: repo.refreshSession,
      httpClient: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'REPORT_CONFLICT',
              'message': 'Username already taken',
              'details': {},
            },
          }),
          409,
        );
      }),
    );
    final authController = AuthController(authRepository: repo, apiClient: api);
    final profileController = ProfileController(
      apiClient: api,
      authController: authController,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: ProfileSetupScreen(
          profileController: profileController,
          authController: authController,
        ),
      ),
    );

    // Invalid username fails client-side validation before hitting network.
    await tester.enterText(
      find.byKey(const Key('profile_username_field')),
      'a!',
    );
    await tester.tap(find.byKey(const Key('profile_save_button')));
    await tester.pump();
    expect(
      find.text('Use 3-32 characters: letters, numbers, _, ., or -.'),
      findsOneWidget,
    );

    // Valid username that collides on server displays inline 409 conflict.
    await tester.enterText(
      find.byKey(const Key('profile_username_field')),
      'taken_handle',
    );
    await tester.tap(find.byKey(const Key('profile_save_button')));
    await tester.pumpAndSettle();

    expect(
      find.text('This username is already taken. Choose another.'),
      findsOneWidget,
    );

    profileController.dispose();
    authController.dispose();
    await repo.dispose();
  });
}
