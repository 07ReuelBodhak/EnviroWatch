import 'dart:async';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/auth/auth_controller.dart';
import 'package:envirowatch/features/auth/auth_repository.dart';
import 'package:envirowatch/features/auth/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _TestAuthRepository implements AuthRepository {
  final _stream = StreamController<bool>.broadcast();
  bool signInCalled = false;
  bool signUpCalled = false;
  bool shouldThrowOnSignIn = false;
  bool signUpHasSession = false;

  @override
  String? get accessToken => null;

  @override
  Stream<bool> get authStateChanges => _stream.stream;

  @override
  Future<String?> refreshSession() async => null;

  @override
  Future<void> signIn({required String email, required String password}) async {
    signInCalled = true;
    if (shouldThrowOnSignIn) {
      throw const AuthFailure('Invalid email or password.');
    }
  }

  @override
  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  }) async {
    signUpCalled = true;
    return AuthSignUpResult(hasSession: signUpHasSession);
  }

  @override
  Future<void> signOut() async {}

  Future<void> dispose() => _stream.close();
}

void main() {
  testWidgets('AuthScreen toggles Sign In / Create Account, checks strength & confirm password, and handles Supabase confirmation error', (tester) async {
    final repo = _TestAuthRepository();
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      getAccessToken: () async => repo.accessToken,
      refreshSession: repo.refreshSession,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    final controller = AuthController(authRepository: repo, apiClient: api);
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AuthScreen(controller: controller),
      ),
    );

    // Default mode is Sign In; no Confirm Password, Google OAuth, or Forgot Password link.
    expect(find.widgetWithText(FilledButton, 'Sign In'), findsOneWidget);
    expect(find.byKey(const Key('auth_confirm_password_field')), findsNothing);
    expect(find.textContaining('Forgot Password'), findsNothing);
    expect(find.textContaining('Google'), findsNothing);

    // Inline validation on empty submit.
    await tester.tap(find.byKey(const Key('auth_submit_button')));
    await tester.pump();
    expect(find.text('Please enter your email address.'), findsOneWidget);
    expect(find.text('Please enter your password.'), findsOneWidget);
    expect(repo.signInCalled, isFalse);

    // Password visibility toggle works.
    final passwordField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('auth_password_field')),
        matching: find.byType(TextField),
      ),
    );
    expect(passwordField.obscureText, isTrue);
    await tester.tap(find.byKey(const Key('auth_password_toggle')));
    await tester.pump();
    final revealedField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('auth_password_field')),
        matching: find.byType(TextField),
      ),
    );
    expect(revealedField.obscureText, isFalse);

    // Switch to Create Account and test min password, strength meter, and confirm password.
    await tester.tap(find.byKey(const Key('auth_tab_create_account')));
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Create Account'), findsOneWidget);
    expect(find.byKey(const Key('auth_confirm_password_field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('auth_email_field')),
      'newuser@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('auth_password_field')),
      '123',
    );
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);

    await tester.tap(find.byKey(const Key('auth_submit_button')));
    await tester.pump();
    expect(find.text('Password must be at least 6 characters.'), findsOneWidget);
    expect(repo.signUpCalled, isFalse);

    // Medium and Strong strength + confirm password mismatch validation.
    await tester.enterText(
      find.byKey(const Key('auth_password_field')),
      'abcdef12',
    );
    await tester.pump();
    expect(find.text('Medium'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('auth_password_field')),
      'Abcdef12!@',
    );
    await tester.pump();
    expect(find.text('Strong'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('auth_confirm_password_field')),
      'different1',
    );
    await tester.ensureVisible(find.byKey(const Key('auth_submit_button')));
    await tester.tap(find.byKey(const Key('auth_submit_button')));
    await tester.pump();
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(repo.signUpCalled, isFalse);

    // Valid Create Account without session stays on AuthScreen with error banner & clears passwords.
    await tester.enterText(
      find.byKey(const Key('auth_confirm_password_field')),
      'Abcdef12!@',
    );
    await tester.ensureVisible(find.byKey(const Key('auth_submit_button')));
    await tester.tap(find.byKey(const Key('auth_submit_button')));
    await tester.pumpAndSettle();

    expect(repo.signUpCalled, isTrue);
    expect(
      find.textContaining('email confirmation is enabled in Supabase'),
      findsOneWidget,
    );

    controller.dispose();
    await repo.dispose();
  });

  testWidgets('AuthScreen displays error banner on invalid credentials', (tester) async {
    final repo = _TestAuthRepository()..shouldThrowOnSignIn = true;
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      getAccessToken: () async => repo.accessToken,
      refreshSession: repo.refreshSession,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    final controller = AuthController(authRepository: repo, apiClient: api);
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: AuthScreen(controller: controller),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('auth_email_field')),
      'user@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('auth_password_field')),
      'wrongpass',
    );
    await tester.tap(find.byKey(const Key('auth_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('Invalid email or password.'), findsOneWidget);

    controller.dispose();
    await repo.dispose();
  });
}
