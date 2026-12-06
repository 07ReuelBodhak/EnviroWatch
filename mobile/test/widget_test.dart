import 'dart:async';

import 'package:envirowatch/core/config/app_config.dart';
import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/auth/auth_controller.dart';
import 'package:envirowatch/features/auth/auth_repository.dart';
import 'package:envirowatch/features/profile/profile_controller.dart';
import 'package:envirowatch/features/shell/home_shell_screen.dart';
import 'package:envirowatch/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _StubAuthRepo implements AuthRepository {
  final _stream = StreamController<bool>.broadcast();

  @override
  String? get accessToken => 'token';

  @override
  Stream<bool> get authStateChanges => _stream.stream;

  @override
  Future<String?> refreshSession() async => 'token';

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
  test('AppConfig.isConfigured checks required Supabase public defines', () {
    const empty = AppConfig(
      supabaseUrl: '',
      supabasePublishableKey: '',
      apiBaseUrl: 'http://10.0.2.2:8000',
    );
    expect(empty.isConfigured, isFalse);
    expect(empty.missingKeys, ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']);

    const valid = AppConfig(
      supabaseUrl: 'https://example.supabase.co',
      supabasePublishableKey: 'sb_publishable_test',
      apiBaseUrl: 'http://10.0.2.2:8000',
    );
    expect(valid.isConfigured, isTrue);
  });

  testWidgets('ConfigurationErrorApp renders readable message', (tester) async {
    await tester.pumpWidget(
      const ConfigurationErrorApp(
        missingKeys: ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'],
      ),
    );
    expect(find.text('Configuration Required'), findsOneWidget);
    expect(
      find.textContaining('SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY'),
      findsOneWidget,
    );
  });

  testWidgets('HomeShellScreen renders 5-tab NavigationBar without Rewards in Light and Dark themes', (tester) async {
    final repo = _StubAuthRepo();
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      getAccessToken: () async => repo.accessToken,
      refreshSession: repo.refreshSession,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    final authController = AuthController(authRepository: repo, apiClient: api)
      ..setProfileReady(
        const UserProfile(
          id: 'u1',
          username: 'priya_nair',
          displayName: 'Priya Nair',
        ),
      );
    final profileController = ProfileController(
      apiClient: api,
      authController: authController,
    );

    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: HomeShellScreen(
            authController: authController,
            profileController: profileController,
          ),
        ),
      );

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('Map'), findsWidgets);
      expect(find.text('Report'), findsOneWidget);
      expect(find.text('Cleanups'), findsOneWidget);
      expect(find.text('Alerts'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Rewards'), findsNothing);
    }

    profileController.dispose();
    authController.dispose();
    await repo.dispose();
  });
}
