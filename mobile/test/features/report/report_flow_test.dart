import 'dart:async';
import 'dart:convert';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/auth/auth_controller.dart';
import 'package:envirowatch/features/auth/auth_repository.dart';
import 'package:envirowatch/features/profile/profile_controller.dart';
import 'package:envirowatch/features/report/local_drafts_repository.dart';
import 'package:envirowatch/features/report/location_service.dart';
import 'package:envirowatch/features/report/report_controller.dart';
import 'package:envirowatch/features/report/report_media_service.dart';
import 'package:envirowatch/features/report/report_tab_screen.dart';
import 'package:envirowatch/features/shell/home_shell_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _InMemoryDraftsStore implements LocalDraftsStore {
  final Map<String, LocalDraft> _items = <String, LocalDraft>{};

  @override
  Future<void> deleteDraft(String localId) async {
    _items.remove(localId);
  }

  @override
  Future<LocalDraft?> getDraft(String localId) async => _items[localId];

  @override
  Future<List<LocalDraft>> listDrafts() async {
    final list = _items.values.toList()
      ..sort((a, b) => b.updatedAtUtc.compareTo(a.updatedAtUtc));
    return list;
  }

  @override
  Future<void> upsertDraft(LocalDraft draft) async {
    _items[draft.localId] = draft;
  }
}

class _FakeMediaService implements ReportMediaService {
  _FakeMediaService({this.capturedPath, this.recoveredPath});

  String? capturedPath;
  String? recoveredPath;
  final Set<String> existingPaths = <String>{};
  final List<String> deletedPaths = <String>[];

  @override
  Future<String?> captureCameraPhoto(String idempotencyKey) async {
    if (capturedPath == null) return null;
    existingPaths.add(capturedPath!);
    return capturedPath;
  }

  @override
  Future<String?> recoverLostPhoto(String idempotencyKey) async {
    if (recoveredPath == null) return null;
    existingPaths.add(recoveredPath!);
    return recoveredPath;
  }

  @override
  bool localImageExists(String path) => existingPaths.contains(path);

  @override
  Future<void> deleteLocalImage(String path) async {
    existingPaths.remove(path);
    deletedPaths.add(path);
  }
}

class _FakeLocationService implements LocationService {
  _FakeLocationService(this.fix);

  LocationFix? fix;

  @override
  Future<LocationFix?> getCurrentLocation() async => fix;
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient({this.onAnalyze, this.onSubmit})
    : super(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token',
        refreshSession: () async => null,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );

  int analyzeCalls = 0;
  int submitCalls = 0;
  bool? lastRequestHumanReview;
  Future<AnalyzeReportResponse> Function()? onAnalyze;
  Future<SubmitReportResponse> Function(String category, String? notes)?
  onSubmit;

  @override
  Future<AnalyzeReportResponse> analyzeReport({
    required String imagePath,
    required double latitude,
    required double longitude,
    required String locationSource,
    double? locationAccuracyM,
    required DateTime observedAtUtc,
    required String idempotencyKey,
  }) async {
    analyzeCalls++;
    if (onAnalyze != null) return onAnalyze!();
    return const AnalyzeReportResponse(
      reportId: 'rep-1',
      status: 'awaiting_user_review',
      analysis: ReportAnalysis(
        schemaVersion: '1',
        classificationStatus: 'classified',
        observations: [
          ReportObservation(
            category: 'stagnant_water',
            description: 'Standing water pooling near a roadside drain.',
            visualEvidence: ['standing water'],
            uncertainty: 'Cannot confirm larvae from photo.',
          ),
        ],
        limitations: ['Non-diagnostic visual observation only.'],
      ),
    );
  }

  @override
  Future<SubmitReportResponse> submitReport({
    required String reportId,
    required String idempotencyKey,
    required String category,
    String? userDescription,
    required double latitude,
    required double longitude,
    required String locationSource,
    required DateTime observedAtUtc,
    bool requestHumanReview = false,
  }) async {
    submitCalls++;
    lastRequestHumanReview = requestHumanReview;
    if (onSubmit != null) return onSubmit!(category, userDescription);
    return SubmitReportResponse(
      id: reportId,
      status: requestHumanReview ? 'pending_human_review' : 'submitted',
      category: category,
      observedAt: observedAtUtc.toIso8601String(),
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
  }
}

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
  group('ReportController & Report UI', () {
    test(
      'offline capture saves draft_local without calling analyzeReport',
      () async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService(capturedPath: '/app/drafts/photo1.jpg');
        final location = _FakeLocationService(
          const LocationFix(latitude: 18.5074, longitude: 73.8077),
        );
        final api = _FakeApiClient();

        final controller = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: location,
          isSupportedPlatform: true,
        );

        final draft = await controller.captureNewDraft();
        expect(draft, isNotNull);
        expect(draft!.status, DraftStatus.draftLocal);
        expect(draft.latitude, 18.5074);
        expect(draft.longitude, 73.8077);
        expect(api.analyzeCalls, 0);
      },
    );

    test(
      'location denial saves needs_location with no invented coordinates and retry recovers',
      () async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService(capturedPath: '/app/drafts/photo2.jpg');
        final location = _FakeLocationService(null);
        final api = _FakeApiClient();

        final controller = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: location,
          isSupportedPlatform: true,
        );

        final draft = await controller.captureNewDraft();
        expect(draft, isNotNull);
        expect(draft!.status, DraftStatus.needsLocation);
        expect(draft.latitude, isNull);
        expect(draft.longitude, isNull);

        location.fix = const LocationFix(latitude: 18.5204, longitude: 73.8567);
        final retried = await controller.retryLocation(draft.localId);
        expect(retried!.status, DraftStatus.draftLocal);
        expect(retried.latitude, 18.5204);
        expect(retried.longitude, 73.8567);
      },
    );

    testWidgets(
      'startup retrieveLostData recovery routes HomeShellScreen to Report tab',
      (tester) async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService(
          recoveredPath: '/app/drafts/recovered.jpg',
        );
        final location = _FakeLocationService(
          const LocationFix(latitude: 18.5074, longitude: 73.8077),
        );
        final api = _FakeApiClient();

        final reportController = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: location,
          isSupportedPlatform: true,
        );
        await reportController.initialize(checkLostData: true);
        expect(reportController.hasRecoveredDraft, isTrue);
        expect(reportController.drafts, hasLength(1));

        final authRepo = _StubAuthRepo();
        final authController = AuthController(
          authRepository: authRepo,
          apiClient: api,
        )..setProfileReady(const UserProfile(id: 'u1', username: 'priya_nair'));
        final profileController = ProfileController(
          apiClient: api,
          authController: authController,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: HomeShellScreen(
              authController: authController,
              profileController: profileController,
              reportController: reportController,
            ),
          ),
        );

        expect(find.text('Capture Hazard Photo'), findsOneWidget);
        expect(find.text('Saved Offline'), findsOneWidget);

        profileController.dispose();
        authController.dispose();
        reportController.dispose();
        await authRepo.dispose();
      },
    );

    testWidgets(
      'resuming awaiting_user_review draft opens review and submits without re-calling analyzeReport',
      (tester) async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService();
        media.existingPaths.add('/app/drafts/ready.jpg');
        final location = _FakeLocationService(
          const LocationFix(latitude: 18.5074, longitude: 73.8077),
        );
        final api = _FakeApiClient();

        final analysis = const ReportAnalysis(
          schemaVersion: '1',
          classificationStatus: 'classified',
          observations: [
            ReportObservation(
              category: 'stagnant_water',
              description: 'Standing water pooling near a roadside drain.',
              visualEvidence: ['standing water'],
              uncertainty: 'Cannot confirm larvae.',
            ),
          ],
          limitations: ['Non-diagnostic observation only.'],
        );

        await store.upsertDraft(
          LocalDraft(
            localId: 'draft-ready',
            idempotencyKey: 'idem-ready',
            localImagePath: '/app/drafts/ready.jpg',
            serverReportId: 'rep-server-1',
            analysisJson: jsonEncode(analysis.toJson()),
            category: 'stagnant_water',
            latitude: 18.5074,
            longitude: 73.8077,
            locationSource: 'gps',
            observedAtUtc: '2026-12-06T08:00:00Z',
            status: DraftStatus.awaitingUserReview,
            updatedAtUtc: '2026-12-06T08:01:00Z',
          ),
        );

        final controller = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: location,
          isSupportedPlatform: true,
        );
        await controller.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ReportTabScreen(
                controller: controller,
                imageBuilder: (_, _) => const ColoredBox(color: Colors.grey),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('resume_review_draft-ready')));
        await tester.pumpAndSettle();

        expect(find.text('Review Report'), findsOneWidget);
        expect(find.text('Stagnant Water'), findsOneWidget);
        expect(api.analyzeCalls, 0);

        await tester.enterText(
          find.byKey(const Key('review_notes_field')),
          'Pooled for 2 days',
        );
        await tester.ensureVisible(
          find.byKey(const Key('submit_report_button')),
        );
        await tester.tap(find.byKey(const Key('submit_report_button')));
        await tester.pumpAndSettle();

        expect(api.analyzeCalls, 0);
        expect(api.submitCalls, 1);
        final updated = await store.getDraft('draft-ready');
        expect(updated!.status, DraftStatus.submitted);
        expect(media.deletedPaths, contains('/app/drafts/ready.jpg'));
      },
    );

    testWidgets(
      '409 duplicate rejection offers Discard Draft without auto-retrying',
      (tester) async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService();
        media.existingPaths.add('/app/drafts/dup.jpg');
        final api = _FakeApiClient(
          onSubmit: (_, _) async {
            throw const ApiException(
              statusCode: 409,
              code: 'IMAGE_REUSE_SUSPECTED',
              message: 'This image appears to duplicate an existing report.',
            );
          },
        );

        await store.upsertDraft(
          LocalDraft(
            localId: 'draft-dup',
            idempotencyKey: 'idem-dup',
            localImagePath: '/app/drafts/dup.jpg',
            serverReportId: 'rep-dup-1',
            analysisJson: jsonEncode(
              const ReportAnalysis(
                schemaVersion: '1',
                classificationStatus: 'classified',
                observations: [],
                limitations: [],
              ).toJson(),
            ),
            category: 'garbage_accumulation',
            latitude: 18.5074,
            longitude: 73.8077,
            locationSource: 'gps',
            observedAtUtc: '2026-12-06T08:00:00Z',
            status: DraftStatus.awaitingUserReview,
            updatedAtUtc: '2026-12-06T08:01:00Z',
          ),
        );

        final controller = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: _FakeLocationService(null),
          isSupportedPlatform: true,
        );
        await controller.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ReportTabScreen(
                controller: controller,
                imageBuilder: (_, _) => const ColoredBox(color: Colors.grey),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('resume_review_draft-dup')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('submit_report_button')),
        );
        await tester.tap(find.byKey(const Key('submit_report_button')));
        await tester.pumpAndSettle();

        expect(api.submitCalls, 1);
        expect(
          find.text('This image appears to duplicate an existing report.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('discard_duplicate_draft_button')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('discard_duplicate_draft_button')),
        );
        await tester.tap(
          find.byKey(const Key('discard_duplicate_draft_button')),
        );
        await tester.pumpAndSettle();

        expect(await store.getDraft('draft-dup'), isNull);
      },
    );

    testWidgets(
      '429 AI_QUOTA_EXHAUSTED shows Retry-After wait seconds without automatic retry',
      (tester) async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService();
        media.existingPaths.add('/app/drafts/quota.jpg');
        final api = _FakeApiClient(
          onAnalyze: () async {
            throw const ApiException(
              statusCode: 429,
              code: 'AI_QUOTA_EXHAUSTED',
              message: 'AI quota reached.',
              retryAfterSeconds: 30,
            );
          },
        );

        await store.upsertDraft(
          LocalDraft(
            localId: 'draft-quota',
            idempotencyKey: 'idem-quota',
            localImagePath: '/app/drafts/quota.jpg',
            latitude: 18.5074,
            longitude: 73.8077,
            locationSource: 'gps',
            observedAtUtc: '2026-12-06T08:00:00Z',
            status: DraftStatus.draftLocal,
            updatedAtUtc: '2026-12-06T08:01:00Z',
          ),
        );

        final controller = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: _FakeLocationService(null),
          isSupportedPlatform: true,
        );
        await controller.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ReportTabScreen(
                controller: controller,
                imageBuilder: (_, _) => const ColoredBox(color: Colors.grey),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('analyze_photo_draft-quota')));
        await tester.pumpAndSettle();

        expect(api.analyzeCalls, 1);
        expect(find.textContaining('Retry after 30s'), findsOneWidget);
      },
    );

    testWidgets('Web/Chrome platform guard shows unsupported-feature card', (
      tester,
    ) async {
      final controller = ReportController(
        apiClient: _FakeApiClient(),
        store: _InMemoryDraftsStore(),
        mediaService: _FakeMediaService(),
        locationService: _FakeLocationService(null),
        isSupportedPlatform: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ReportTabScreen(controller: controller)),
        ),
      );

      expect(
        find.byKey(const Key('unsupported_platform_card')),
        findsOneWidget,
      );
      expect(find.text('Android App Required'), findsOneWidget);
      expect(find.byKey(const Key('capture_hazard_photo_button')), findsNothing);
    });

    testWidgets(
      'V2 not_reportable shows explanation card, disables normal submit, and supports requestHumanReview dispute',
      (tester) async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService();
        media.existingPaths.add('/app/drafts/minor.jpg');
        final api = _FakeApiClient();

        const analysis = ReportAnalysis(
          schemaVersion: '2',
          classificationStatus: 'classified',
          reportability: 'not_reportable',
          hazardCertainty: 'standard_observable',
          aiConfidence: 'high',
          environmentalSeverity: 'insignificant',
          requiresHumanReview: false,
          screeningExplanation: 'Single discarded wrapper on pavement.',
          observations: [
            ReportObservation(
              category: 'garbage_accumulation',
              description: 'One small wrapper on sidewalk.',
              visualEvidence: ['single wrapper'],
              uncertainty: 'None.',
            ),
          ],
          limitations: ['Visual inspection only.'],
        );

        await store.upsertDraft(
          LocalDraft(
            localId: 'draft-minor',
            idempotencyKey: 'idem-minor',
            localImagePath: '/app/drafts/minor.jpg',
            serverReportId: 'rep-minor',
            analysisJson: jsonEncode(analysis.toJson()),
            category: 'garbage_accumulation',
            latitude: 18.5074,
            longitude: 73.8077,
            locationSource: 'gps',
            observedAtUtc: '2026-12-06T08:00:00Z',
            status: DraftStatus.awaitingUserReview,
            updatedAtUtc: '2026-12-06T08:01:00Z',
          ),
        );

        final controller = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: _FakeLocationService(null),
          isSupportedPlatform: true,
        );
        await controller.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ReportTabScreen(
                controller: controller,
                imageBuilder: (_, _) => const ColoredBox(color: Colors.grey),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('resume_review_draft-minor')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('not_reportable_card')), findsOneWidget);
        expect(
          find.text('Not Eligible for Priority Incident Report'),
          findsOneWidget,
        );
        expect(
          find.text('Single discarded wrapper on pavement.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('submit_report_button')), findsNothing);
        expect(find.text('AI Confidence: High'), findsOneWidget);
        expect(find.text('Severity: Insignificant'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('request_human_review_button')),
        );
        await tester.tap(find.byKey(const Key('request_human_review_button')));
        await tester.pumpAndSettle();

        expect(api.submitCalls, 1);
        expect(api.lastRequestHumanReview, isTrue);
        final updated = await store.getDraft('draft-minor');
        expect(updated?.status, DraftStatus.pendingHumanReview);
        expect(find.text('Pending Human Review'), findsOneWidget);
      },
    );

    testWidgets(
      'V2 visually_suspected_hazardous separates confidence vs severity and requires human review',
      (tester) async {
        final store = _InMemoryDraftsStore();
        final media = _FakeMediaService();
        media.existingPaths.add('/app/drafts/haz.jpg');
        final api = _FakeApiClient();

        const analysis = ReportAnalysis(
          schemaVersion: '2',
          classificationStatus: 'uncertain',
          reportability: 'uncertain',
          hazardCertainty: 'visually_suspected_hazardous',
          aiConfidence: 'low',
          environmentalSeverity: 'high',
          requiresHumanReview: true,
          screeningExplanation:
              'Possible chemical container leakage requires human review.',
          observations: [
            ReportObservation(
              category: 'open_sewage',
              description: 'Dark residue leaking near drain.',
              visualEvidence: ['dark residue'],
              uncertainty: 'Cannot confirm chemical composition.',
            ),
          ],
          limitations: ['Visual inspection only.'],
        );

        await store.upsertDraft(
          LocalDraft(
            localId: 'draft-haz',
            idempotencyKey: 'idem-haz',
            localImagePath: '/app/drafts/haz.jpg',
            serverReportId: 'rep-haz',
            analysisJson: jsonEncode(analysis.toJson()),
            category: 'open_sewage',
            latitude: 18.5074,
            longitude: 73.8077,
            locationSource: 'gps',
            observedAtUtc: '2026-12-06T08:00:00Z',
            status: DraftStatus.awaitingUserReview,
            updatedAtUtc: '2026-12-06T08:01:00Z',
          ),
        );

        final controller = ReportController(
          apiClient: api,
          store: store,
          mediaService: media,
          locationService: _FakeLocationService(null),
          isSupportedPlatform: true,
        );
        await controller.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ReportTabScreen(
                controller: controller,
                imageBuilder: (_, _) => const ColoredBox(color: Colors.grey),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('resume_review_draft-haz')));
        await tester.pumpAndSettle();

        expect(find.text('AI Confidence: Low'), findsOneWidget);
        expect(find.text('Severity: High'), findsOneWidget);
        expect(
          find.text('Suspected Hazardous — Human Review Required'),
          findsOneWidget,
        );
        expect(find.textContaining('Confirmed Toxic'), findsNothing);
        expect(
          find.byKey(const Key('human_review_required_banner')),
          findsOneWidget,
        );
        expect(find.text('Submit for Human Review'), findsOneWidget);
      },
    );
  });
}
