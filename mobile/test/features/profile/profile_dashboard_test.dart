import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/auth/auth_controller.dart';
import 'package:envirowatch/features/auth/auth_repository.dart';
import 'package:envirowatch/features/cleanups/cleanup_detail_sheet.dart';
import 'package:envirowatch/features/profile/profile_avatar_service.dart';
import 'package:envirowatch/features/profile/profile_controller.dart';
import 'package:envirowatch/features/profile/profile_dashboard_controller.dart';
import 'package:envirowatch/features/profile/profile_screen.dart';
import 'package:envirowatch/features/report/local_drafts_repository.dart';
import 'package:envirowatch/features/report/location_service.dart';
import 'package:envirowatch/features/report/report_controller.dart';
import 'package:envirowatch/features/report/report_media_service.dart';
import 'package:envirowatch/features/report/report_tab_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeAuthRepository implements AuthRepository {
  final _controller = StreamController<bool>.broadcast();
  bool signedOut = false;

  @override
  String? get accessToken => signedOut ? null : 'token-1';

  @override
  Stream<bool> get authStateChanges => _controller.stream;

  @override
  Future<String?> refreshSession() async => accessToken;

  @override
  Future<void> signIn({required String email, required String password}) async {}

  @override
  Future<void> signOut() async {
    signedOut = true;
    _controller.add(false);
  }

  @override
  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  }) async => const AuthSignUpResult(hasSession: true);
}

class _FakeProfileAvatarService implements ProfileAvatarService {
  // 1x1 valid transparent PNG bytes
  static final Uint8List validPng = Uint8List.fromList(const <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  @override
  Future<PickedAvatar?> pickFromCamera() async =>
      PickedAvatar(bytes: validPng, filename: 'camera_avatar.png');

  @override
  Future<PickedAvatar?> pickFromGallery() async =>
      PickedAvatar(bytes: validPng, filename: 'gallery_avatar.png');
}

class _StubReportMediaService implements ReportMediaService {
  @override
  Future<String?> captureCameraPhoto(String idempotencyKey) async => null;

  @override
  Future<void> deleteLocalImage(String path) async {}

  @override
  bool localImageExists(String path) => false;

  @override
  Future<String?> recoverLostPhoto(String idempotencyKey) async => null;
}

class _StubLocationService implements LocationService {
  @override
  Future<LocationFix?> getCurrentLocation() async => null;
}

class _InMemoryDraftsStore implements LocalDraftsStore {
  @override
  Future<void> deleteDraft(String localId) async {}

  @override
  Future<LocalDraft?> getDraft(String localId) async => null;

  @override
  Future<List<LocalDraft>> listDrafts() async => const <LocalDraft>[];

  @override
  Future<void> upsertDraft(LocalDraft draft) async {}
}

void main() {
  group('ProfileDashboard & Restriction UI', () {
    testWidgets(
      'renders stats, badges, sub-screens (all NGO states), avatar preview/upload/remove, appeal, and delete account',
      (tester) async {
        final futureExpiry = DateTime.now().toUtc().add(const Duration(days: 2));
        bool avatarPresent = false;
        bool appealSubmitted = false;
        bool accountDeleted = false;
        String? lastAppealReason;

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/profile' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'user_id': 'u-1',
                'username': 'alex_morgan',
                'display_name': 'Alex Morgan',
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/profile/dashboard' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'profile': {
                  'user_id': 'u-1',
                  'username': 'alex_morgan',
                  'display_name': 'Alex Morgan',
                  'avatar_url': avatarPresent
                      ? 'https://example.com/avatar.png'
                      : null,
                  'is_deleted': false,
                  'created_at': '2026-12-01T00:00:00Z',
                },
                'stats': {
                  'verified_reports_count': 12,
                  'completed_cleanups_count': 4,
                  'total_verified_hours': 16.0,
                  'earned_badges_count': 1,
                },
                'badges': [
                  {
                    'code': 'first_report',
                    'category': 'reporting',
                    'title': 'First Report',
                    'description': 'Submit 1 verified report',
                    'milestone_count': 1,
                    'progress': 1,
                    'earned': true,
                    'earned_at': '2026-12-02T00:00:00Z',
                  },
                  {
                    'code': 'env_watcher',
                    'category': 'reporting',
                    'title': 'Environmental Watcher',
                    'description': 'Submit 15 verified reports',
                    'milestone_count': 15,
                    'progress': 12,
                    'earned': false,
                  },
                ],
                'my_reports': [
                  {
                    'id': 'rep-1',
                    'category': 'stagnant_water',
                    'status': 'verified',
                    'reportability': 'reportable',
                    'public_location': {'latitude': 19.08, 'longitude': 72.88},
                    'observed_at': '2026-12-05T10:00:00Z',
                    'created_at': '2026-12-05T10:05:00Z',
                  },
                ],
                'ngo_history': [
                  for (final entry in [
                    ('cp-1', 'applied', false, false, 0.0),
                    ('cp-2', 'accepted', false, false, 0.0),
                    ('cp-3', 'confirmed', false, false, 0.0),
                    ('cp-4', 'attended', true, false, 2.5),
                    ('cp-5', 'completed', true, true, 4.0),
                    ('cp-6', 'no_show', false, false, 0.0),
                    ('cp-7', 'cancelled', false, false, 0.0),
                  ])
                    {
                      'project_id': entry.$1,
                      'project_title': 'Project ${entry.$1}',
                      'ngo_name': 'GreenEarth NGO',
                      'project_status': 'active',
                      'application_status': entry.$2,
                      'participation_type': 'volunteer_unpaid',
                      'role_name': 'Volunteer',
                      'verified_hours': entry.$5,
                      'training_completed': entry.$3,
                      'training_code': entry.$3 ? 'TRN-01' : null,
                      'certificate_issued': entry.$4,
                      'compensation_status': 'not_applicable',
                      'payout_amount_inr': 0.0,
                      'scheduled_start': '2026-12-03T08:00:00Z',
                      'scheduled_end': '2026-12-03T12:00:00Z',
                    },
                ],
                'active_restriction': {
                  'id': 'res-1',
                  'violation_number': 1,
                  'reason': 'Duplicate submission under review',
                  'restricted_from': '2026-12-06T00:00:00Z',
                  'restricted_until': futureExpiry.toIso8601String(),
                  'manual_review_required': false,
                  'status': 'active',
                  'appeal_status': appealSubmitted ? 'pending' : null,
                },
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/profile/avatar' &&
              request.method == 'POST') {
            avatarPresent = true;
            return http.Response(
              jsonEncode({
                'avatar_storage_path': 'avatars/u-1/avatar.png',
                'avatar_url': null,
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/profile/avatar' &&
              request.method == 'DELETE') {
            avatarPresent = false;
            return http.Response(jsonEncode({'deleted': true}), 200);
          }
          if (request.url.path == '/api/v1/restrictions/res-1/appeal' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            lastAppealReason = body['appeal_reason'] as String?;
            appealSubmitted = true;
            return http.Response(
              jsonEncode({
                'id': 'app-1',
                'restriction_id': 'res-1',
                'appeal_reason': lastAppealReason,
                'status': 'pending',
                'created_at': '2026-12-06T12:00:00Z',
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/profile/delete' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (body['password'] == 'pass123' &&
                body['confirmation'] == 'DELETE') {
              accountDeleted = true;
              return http.Response(
                jsonEncode({
                  'user_id': 'u-1',
                  'anonymized_username': 'deleted_user_99',
                  'auth_deleted': true,
                  'avatar_deleted': true,
                  'deleted_at': '2026-12-06T12:00:00Z',
                }),
                200,
              );
            }
          }
          return http.Response('Not found', 404);
        });

        final authRepo = _FakeAuthRepository();
        final apiClient = ApiClient(
          baseUrl: 'http://localhost:8000',
          getAccessToken: () async => authRepo.accessToken,
          refreshSession: authRepo.refreshSession,
          httpClient: mockHttp,
        );
        final authController = AuthController(
          authRepository: authRepo,
          apiClient: apiClient,
        );
        await authController.initialize();
        final profileController = ProfileController(
          apiClient: apiClient,
          authController: authController,
        );
        final dashboardController = ProfileDashboardController(
          apiClient: apiClient,
          authController: authController,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ProfileScreen(
                profileController: profileController,
                authController: authController,
                dashboardController: dashboardController,
                avatarService: _FakeProfileAvatarService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Stats & badges
        expect(find.text('Alex Morgan'), findsOneWidget);
        expect(find.text('@alex_morgan'), findsOneWidget);
        expect(find.text('12'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        expect(find.text('16h'), findsOneWidget);
        expect(find.text('First Report'), findsOneWidget);
        expect(
          find.text('Next Milestone: Environmental Watcher'),
          findsOneWidget,
        );

        // Active restriction banner + Appeal flow
        expect(find.byKey(const Key('active_restriction_banner')), findsOneWidget);
        expect(find.text('Duplicate submission under review'), findsOneWidget);
        await tester.tap(find.byKey(const Key('restriction_appeal_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('appeal_reason_field')),
          'This was a distinct roadside dump.',
        );
        await tester.tap(find.byKey(const Key('submit_appeal_confirm_button')));
        await tester.pumpAndSettle();
        expect(lastAppealReason, 'This was a distinct roadside dump.');
        expect(find.text('Appeal Pending'), findsOneWidget);

        // Avatar gallery pick -> 1:1 preview -> upload
        await tester.tap(find.byKey(const Key('profile_avatar_edit_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('avatar_pick_gallery')));
        await tester.pumpAndSettle();
        expect(find.text('Preview Avatar'), findsOneWidget);
        expect(find.byType(AspectRatio), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('avatar_preview_confirm_button')),
        );
        await tester.pumpAndSettle();
        expect(avatarPresent, isTrue);

        // Avatar remove
        await tester.tap(find.byKey(const Key('profile_avatar_edit_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('avatar_remove')));
        await tester.pumpAndSettle();
        expect(avatarPresent, isFalse);

        // My Reports sub-screen
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_my_reports_row')),
          200,
        );
        await tester.tap(find.byKey(const Key('profile_my_reports_row')));
        await tester.pumpAndSettle();
        expect(find.text('My Reports'), findsOneWidget);
        expect(find.byKey(const Key('my_report_item_rep-1')), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // My NGO Activities sub-screen (all 7 states)
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_ngo_activities_row')),
          200,
        );
        await tester.tap(find.byKey(const Key('profile_ngo_activities_row')));
        await tester.pumpAndSettle();
        expect(find.text('Applied'), findsOneWidget);
        expect(find.text('Accepted'), findsOneWidget);
        expect(find.text('Confirmed'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const Key('ngo_activity_cp-7')),
          200,
        );
        expect(find.text('Attended'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('No-Show'), findsOneWidget);
        expect(find.text('Cancelled'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Certificates & Training sub-screen
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_certificates_row')),
          200,
        );
        await tester.tap(find.byKey(const Key('profile_certificates_row')));
        await tester.pumpAndSettle();
        expect(find.text('Certificate Issued'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Badge Catalogue sub-screen
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_badge_catalogue_row')),
          200,
        );
        await tester.tap(find.byKey(const Key('profile_badge_catalogue_row')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('badge_catalogue_item_env_watcher')),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Dismiss any active SnackBar and scroll to bottom before tapping Delete Account
        ScaffoldMessenger.of(
          tester.element(find.byType(ProfileScreen)),
        ).clearSnackBars();
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();

        final deleteRow = find.byKey(const Key('profile_delete_account_row'));
        await tester.tap(deleteRow);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('delete_account_password_field')),
          'pass123',
        );
        await tester.enterText(
          find.byKey(const Key('delete_account_confirm_field')),
          'DELETE',
        );
        await tester.tap(
          find.byKey(const Key('confirm_delete_account_button')),
        );
        await tester.pumpAndSettle();

        expect(accountDeleted, isTrue);
        expect(authRepo.signedOut, isTrue);
        expect(authController.status, AuthStatus.unauthenticated);
      },
    );

    testWidgets(
      'active restriction disables Report capture and Cleanup apply buttons',
      (tester) async {
        final futureExpiry = DateTime.now().toUtc().add(const Duration(days: 1));
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/api/v1/profile' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'user_id': 'u-1',
                'username': 'alex_morgan',
                'display_name': 'Alex Morgan',
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/profile/dashboard') {
            return http.Response(
              jsonEncode({
                'profile': {
                  'user_id': 'u-1',
                  'username': 'alex_morgan',
                  'display_name': 'Alex Morgan',
                },
                'stats': {
                  'verified_reports_count': 1,
                  'completed_cleanups_count': 0,
                  'total_verified_hours': 0,
                  'earned_badges_count': 0,
                },
                'badges': [],
                'my_reports': [],
                'ngo_history': [],
                'active_restriction': {
                  'id': 'res-1',
                  'violation_number': 1,
                  'reason': 'Temporary cooldown for unverified uploads',
                  'restricted_from': '2026-12-06T00:00:00Z',
                  'restricted_until': futureExpiry.toIso8601String(),
                  'manual_review_required': false,
                  'status': 'active',
                },
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        });

        final authRepo = _FakeAuthRepository();
        final apiClient = ApiClient(
          baseUrl: 'http://localhost:8000',
          getAccessToken: () async => authRepo.accessToken,
          refreshSession: authRepo.refreshSession,
          httpClient: mockHttp,
        );
        final authController = AuthController(
          authRepository: authRepo,
          apiClient: apiClient,
        );
        await authController.initialize();
        final dashboardController = ProfileDashboardController(
          apiClient: apiClient,
          authController: authController,
        );
        await dashboardController.loadDashboard();
        expect(dashboardController.isRestricted, isTrue);

        final reportController = ReportController(
          apiClient: apiClient,
          store: _InMemoryDraftsStore(),
          mediaService: _StubReportMediaService(),
          locationService: _StubLocationService(),
          isSupportedPlatform: true,
        );
        await reportController.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ReportTabScreen(
                controller: reportController,
                dashboardController: dashboardController,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('active_restriction_banner')), findsOneWidget);
        final captureBtn = tester.widget<FilledButton>(
          find.byKey(const Key('capture_hazard_photo_button')),
        );
        expect(captureBtn.onPressed, isNull);

        final project = CleanupProject(
          id: 'cp-1',
          clusterId: 'hs-1',
          ngoId: 'ngo-1',
          ngoName: 'CleanRiver NGO',
          title: 'Riverbank Cleanup',
          publicLocation: const MapPublicLocation(
            latitude: 19.08,
            longitude: 72.88,
          ),
          scheduledStart: DateTime.utc(2026, 12, 10, 8),
          scheduledEnd: DateTime.utc(2026, 12, 10, 12),
          safetyRequirements: 'Gloves and boots required',
          participantRoles: const [],
          budgetInr: 5000,
          fundingStatus: 'approved',
          projectStatus: 'active',
          overlapReviewRequired: false,
          remediationStatus: 'open',
          userIsOriginalReporter: false,
          createdAt: DateTime.utc(2026, 12, 5),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: CleanupDetailSheet(
                apiClient: apiClient,
                projectId: project.id,
                initialProject: project,
                dashboardController: dashboardController,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('active_restriction_banner')), findsOneWidget);
        final applyPaidBtn = tester.widget<FilledButton>(
          find.byKey(const Key('apply_paid_button')),
        );
        final volunteerBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('volunteer_unpaid_button')),
        );
        expect(applyPaidBtn.onPressed, isNull);
        expect(volunteerBtn.onPressed, isNull);
      },
    );

    test('ReportMediaService still has zero ImageSource.gallery', () {
      final source = File(
        'lib/features/report/report_media_service.dart',
      ).readAsStringSync();
      expect(source.contains('ImageSource.gallery'), isFalse);
      expect(source.contains('ImageSource.camera'), isTrue);
    });
  });
}
