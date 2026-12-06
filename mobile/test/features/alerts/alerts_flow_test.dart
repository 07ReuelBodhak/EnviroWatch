import 'dart:convert';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/alerts/alerts_controller.dart';
import 'package:envirowatch/features/alerts/alerts_tab_screen.dart';
import 'package:envirowatch/features/auth/auth_controller.dart';
import 'package:envirowatch/features/auth/auth_repository.dart';
import 'package:envirowatch/features/profile/profile_controller.dart';
import 'package:envirowatch/features/report/location_service.dart';
import 'package:envirowatch/features/shell/home_shell_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeLocationService implements LocationService {
  _FakeLocationService(this.fix);
  LocationFix? fix;

  @override
  Future<LocationFix?> getCurrentLocation() async => fix;
}

class _FakeAuthRepository implements AuthRepository {
  @override
  String? get accessToken => 'token-1';

  @override
  Stream<bool> get authStateChanges => const Stream.empty();

  @override
  Future<String?> refreshSession() async => 'token-1';

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> signOut() async {}

  @override
  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  }) async => const AuthSignUpResult(hasSession: true);
}

void main() {
  group('AlertsController & AlertsTabScreen', () {
    test('savePreferences blocks alertsEnabled=true without coordinates', () async {
      var patchCalls = 0;
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((request) async {
          if (request.method == 'PATCH' &&
              request.url.path == '/api/v1/alerts/preferences') {
            patchCalls++;
          }
          return http.Response('{}', 200);
        }),
      );

      final controller = AlertsController(
        apiClient: api,
        locationService: _FakeLocationService(null),
      );

      final saved = await controller.savePreferences(
        alertsEnabled: true,
        homeLatitude: null,
        homeLongitude: null,
        radiusM: 2000,
        categories: ['stagnant_water'],
      );

      expect(saved, isFalse);
      expect(patchCalls, 0);
      expect(controller.preferencesError, isNotNull);
      controller.dispose();
    });

    testWidgets('inbox loads, marks alert read, updates nav badge, and saves preferences with GPS', (
      tester,
    ) async {
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((request) async {
          if (request.method == 'GET' && request.url.path == '/api/v1/alerts') {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'al-1',
                    'cluster_id': 'cl-1',
                    'assessment_id': 'as-1',
                    'title': 'High Risk: Stagnant Water',
                    'body': '3 reports detected within 500m.',
                    'status': 'unread',
                    'created_at': '2026-12-06T08:00:00Z',
                    'read_at': null,
                  },
                ],
              }),
              200,
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/api/v1/alerts/al-1/read') {
            return http.Response(
              jsonEncode({
                'id': 'al-1',
                'cluster_id': 'cl-1',
                'assessment_id': 'as-1',
                'title': 'High Risk: Stagnant Water',
                'body': '3 reports detected within 500m.',
                'status': 'read',
                'created_at': '2026-12-06T08:00:00Z',
                'read_at': '2026-12-06T08:05:00Z',
              }),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/alerts/preferences') {
            return http.Response(
              jsonEncode({
                'user_id': 'user-1',
                'alerts_enabled': false,
                'home_location_approx': null,
                'radius_m': 2000,
                'categories': [],
                'updated_at': '2026-12-06T08:00:00Z',
              }),
              200,
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/api/v1/alerts/preferences') {
            return http.Response(
              jsonEncode({
                'user_id': 'user-1',
                'alerts_enabled': true,
                'home_location_approx': {'latitude': 19.08, 'longitude': 72.88},
                'radius_m': 2000,
                'categories': ['stagnant_water'],
                'updated_at': '2026-12-06T08:10:00Z',
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final authController = AuthController(
        authRepository: _FakeAuthRepository(),
        apiClient: api,
      );
      final profileController = ProfileController(
        apiClient: api,
        authController: authController,
      );
      final alertsController = AlertsController(
        apiClient: api,
        locationService: _FakeLocationService(
          const LocationFix(latitude: 19.076, longitude: 72.8777),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.light,
          home: HomeShellScreen(
            authController: authController,
            profileController: profileController,
            alertsController: alertsController,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Unread count badge should be 1.
      expect(alertsController.unreadCount, 1);
      expect(find.text('1'), findsOneWidget);

      // Navigate to Alerts tab.
      await tester.tap(find.text('Alerts'));
      await tester.pumpAndSettle();

      expect(find.text('1 unread alert'), findsOneWidget);
      expect(find.text('High Risk: Stagnant Water'), findsOneWidget);

      // Tap alert row to mark as read.
      await tester.tap(find.byKey(const Key('alert_row_al-1')));
      await tester.pumpAndSettle();
      expect(alertsController.unreadCount, 0);
      expect(find.text('All caught up'), findsOneWidget);

      // Open Preferences sheet.
      await tester.tap(find.byKey(const Key('alerts_preferences_button')));
      await tester.pumpAndSettle();

      // Attempting to toggle alerts ON without GPS coordinates shows inline error.
      await tester.tap(find.byKey(const Key('alerts_enabled_switch')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('alerts_preferences_error')), findsOneWidget);

      // Capture GPS, enable alerts, select category, and save.
      await tester.tap(find.byKey(const Key('alerts_use_gps_button')));
      await tester.pumpAndSettle();
      expect(find.text('Approx. 19.08, 72.88'), findsOneWidget);

      await tester.tap(find.byKey(const Key('alerts_enabled_switch')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('alerts_save_preferences_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('alerts_save_preferences_button')));
      await tester.pumpAndSettle();

      expect(alertsController.preferences?.alertsEnabled, isTrue);
      alertsController.dispose();
    });

    testWidgets('shows offline error and retry button in Dark theme', (
      tester,
    ) async {
      var fail = true;
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((request) async {
          if (fail) {
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 'INTERNAL_ERROR',
                  'message': 'Offline error',
                  'details': {},
                },
              }),
              500,
            );
          }
          if (request.url.path == '/api/v1/alerts') {
            return http.Response(jsonEncode({'data': []}), 200);
          }
          return http.Response(
            jsonEncode({
              'user_id': 'u-1',
              'alerts_enabled': false,
              'home_location_approx': null,
              'radius_m': 2000,
              'categories': [],
              'updated_at': '2026-12-06T08:00:00Z',
            }),
            200,
          );
        }),
      );

      final controller = AlertsController(
        apiClient: api,
        locationService: _FakeLocationService(null),
      );
      await controller.initialize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          home: Scaffold(body: AlertsTabScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('alerts_retry_button')), findsOneWidget);
      fail = false;
      await tester.tap(find.byKey(const Key('alerts_retry_button')));
      await tester.pumpAndSettle();

      expect(find.text('No Alerts Yet'), findsOneWidget);
      controller.dispose();
    });
  });
}
