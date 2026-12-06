import 'dart:convert';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/cleanups/cleanup_detail_sheet.dart';
import 'package:envirowatch/features/cleanups/cleanups_controller.dart';
import 'package:envirowatch/features/cleanups/cleanups_tab_screen.dart';
import 'package:envirowatch/features/map/hotspot_detail_sheet.dart';
import 'package:envirowatch/features/map/map_controller.dart';
import 'package:envirowatch/features/report/location_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _NoopLocationService implements LocationService {
  @override
  Future<LocationFix?> getCurrentLocation() async => null;
}

Map<String, dynamic> _sampleProjectJson({
  String id = 'cp-1',
  String ngoName = 'Riverkeepers Trust',
  String title = 'Drainage Desilting Drive',
  String fundingStatus = 'approved',
  String projectStatus = 'open',
  bool userIsOriginalReporter = false,
}) {
  return <String, dynamic>{
    'id': id,
    'cluster_id': 'cl-1',
    'ngo_id': 'ngo-1',
    'ngo_name': ngoName,
    'title': title,
    'public_location': {'latitude': 19.08, 'longitude': 72.88},
    'scheduled_start': '2026-12-10T07:30:00Z',
    'scheduled_end': '2026-12-10T11:30:00Z',
    'safety_requirements': 'Gloves, boots, and mask required.',
    'participant_roles': [
      {
        'role_name': 'Field Crew',
        'compensation_terms': 'Fixed 4-hr shift stipend - Safety gear & tools provided',
        'shift_stipend_inr': 500,
      },
    ],
    'budget_inr': 12000,
    'funding_status': fundingStatus,
    'project_status': projectStatus,
    'overlap_review_required': false,
    'remediation_status': 'scheduled',
    'user_is_original_reporter': userIsOriginalReporter,
    'created_at': '2026-12-06T08:00:00Z',
  };
}

ApiClient _makeApi(MockClient mockClient) {
  return ApiClient(
    baseUrl: 'http://localhost:8000',
    getAccessToken: () async => 'token',
    refreshSession: () async => null,
    httpClient: mockClient,
  );
}

void main() {
  testWidgets('CleanupsTabScreen handles error+retry, empty, and loaded states', (
    tester,
  ) async {
    var callCount = 0;
    final api = _makeApi(
      MockClient((request) async {
        callCount++;
        if (callCount == 1) {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'INTERNAL_ERROR',
                'message': 'Temporary outage',
              },
            }),
            500,
          );
        }
        if (callCount == 2) {
          return http.Response(jsonEncode({'data': []}), 200);
        }
        return http.Response(
          jsonEncode({
            'data': [_sampleProjectJson()],
          }),
          200,
        );
      }),
    );

    final controller = CleanupsController(apiClient: api);
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: CleanupsTabScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Temporary outage'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cleanups_retry_button')));
    await tester.pumpAndSettle();

    expect(find.text('No active cleanup projects right now.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cleanups_empty_refresh_button')));
    await tester.pumpAndSettle();

    expect(find.text('Riverkeepers Trust'), findsOneWidget);
    expect(find.text('Drainage Desilting Drive'), findsOneWidget);
    expect(find.text('Funded & Open'), findsOneWidget);

    controller.dispose();
  });

  testWidgets(
    'Original reporter blocks Paid option and allows Unpaid Volunteer',
    (tester) async {
      String? postedParticipationType;
      final api = _makeApi(
        MockClient((request) async {
          if (request.method == 'POST' &&
              request.url.path == '/api/v1/cleanups/cp-rep/apply') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            postedParticipationType = body['participation_type'] as String?;
            return http.Response(
              jsonEncode({
                'id': 'app-1',
                'project_id': 'cp-rep',
                'user_id': 'u-1',
                'role_name': body['role_name'],
                'participation_type': postedParticipationType,
                'status': 'applied',
                'is_original_reporter': true,
                'created_at': '2026-12-06T09:00:00Z',
              }),
              201,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final project = CleanupProject.fromJson(
        _sampleProjectJson(id: 'cp-rep', userIsOriginalReporter: true),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CleanupDetailSheet(
              apiClient: api,
              projectId: project.id,
              initialProject: project,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('original_reporter_paid_blocked_notice')),
        findsOneWidget,
      );
      expect(
        find.textContaining('paid cleanup is unavailable for this incident'),
        findsOneWidget,
      );

      final paidButton = tester.widget<FilledButton>(
        find.byKey(const Key('apply_paid_button')),
      );
      expect(paidButton.onPressed, isNull);

      final unpaidFinder = find.byKey(const Key('volunteer_unpaid_button'));
      await tester.ensureVisible(unpaidFinder);
      await tester.tap(unpaidFinder);
      await tester.pumpAndSettle();

      expect(postedParticipationType, 'volunteer_unpaid');
      expect(
        find.byKey(const Key('cleanup_application_confirmation')),
        findsOneWidget,
      );
    },
  );

  testWidgets('Non-reporter can apply as paid', (tester) async {
    String? postedParticipationType;
    final api = _makeApi(
      MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/cleanups/cp-open/apply') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          postedParticipationType = body['participation_type'] as String?;
          return http.Response(
            jsonEncode({
              'id': 'app-2',
              'project_id': 'cp-open',
              'user_id': 'u-2',
              'role_name': body['role_name'],
              'participation_type': postedParticipationType,
              'status': 'applied',
              'is_original_reporter': false,
              'created_at': '2026-12-06T09:00:00Z',
            }),
            201,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final project = CleanupProject.fromJson(
      _sampleProjectJson(id: 'cp-open', userIsOriginalReporter: false),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: CleanupDetailSheet(
            apiClient: api,
            projectId: project.id,
            initialProject: project,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('original_reporter_paid_blocked_notice')),
      findsNothing,
    );

    final paidFinder = find.byKey(const Key('apply_paid_button'));
    await tester.ensureVisible(paidFinder);
    await tester.tap(paidFinder);
    await tester.pumpAndSettle();

    expect(postedParticipationType, 'paid');
    expect(
      find.byKey(const Key('cleanup_application_confirmation')),
      findsOneWidget,
    );
  });

  testWidgets('NGO / Reviewer sheet approves funding and updates project', (
    tester,
  ) async {
    var fundingApproved = false;
    final api = _makeApi(
      MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/v1/cleanups') {
          return http.Response(
            jsonEncode({
              'data': [
                _sampleProjectJson(
                  id: 'cp-fund',
                  fundingStatus: 'pending_review',
                  projectStatus: 'proposed',
                ),
              ],
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/cleanups/cp-fund/approve-funding') {
          fundingApproved = true;
          return http.Response(
            jsonEncode(
              _sampleProjectJson(
                id: 'cp-fund',
                fundingStatus: 'approved',
                projectStatus: 'open',
              ),
            ),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final controller = CleanupsController(apiClient: api);
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: CleanupsTabScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ngo_actions_button')));
    await tester.pumpAndSettle();

    expect(find.text('NGO / Reviewer Actions'), findsOneWidget);
    final submitFinder = find.byKey(const Key('ngo_action_submit_button'));
    await tester.ensureVisible(submitFinder);
    await tester.tap(submitFinder);
    await tester.pumpAndSettle();

    expect(fundingApproved, isTrue);
    expect(find.byKey(const Key('ngo_action_success')), findsOneWidget);
    expect(controller.projects.single.fundingStatus, 'approved');

    controller.dispose();
  });

  testWidgets(
    'HotspotDetailSheet shows View Cleanup Opportunity and opens CleanupDetailSheet',
    (tester) async {
      final api = _makeApi(
        MockClient((request) async {
          if (request.url.path == '/api/v1/hotspots/hs-1') {
            return http.Response(
              jsonEncode({
                'id': 'hs-1',
                'status': 'active',
                'primary_category': 'stagnant_water',
                'public_location': {'latitude': 19.08, 'longitude': 72.88},
                'extent_radius_m': 250,
                'report_count': 4,
                'distinct_user_count': 3,
                'priority': 'high',
                'rationale': 'Multiple nearby reports.',
                'limitations': ['Non-diagnostic screening only.'],
                'report_ids': ['r-1'],
                'started_at': '2026-12-05T08:00:00Z',
                'last_observed_at': '2026-12-06T08:00:00Z',
                'remediation_status': 'scheduled',
                'requires_reassessment': false,
                'active_cleanup_project_id': 'cp-hs',
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/cleanups/cp-hs') {
            return http.Response(
              jsonEncode(_sampleProjectJson(id: 'cp-hs')),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final mapCtrl = MapController(
        apiClient: api,
        locationService: _NoopLocationService(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: HotspotDetailSheet(
              controller: mapCtrl,
              hotspotId: 'hs-1',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ctaFinder = find.byKey(
        const Key('view_cleanup_opportunity_button'),
      );
      expect(ctaFinder, findsOneWidget);
      await tester.ensureVisible(ctaFinder);
      await tester.tap(ctaFinder);
      await tester.pumpAndSettle();

      expect(find.text('Drainage Desilting Drive'), findsOneWidget);
      expect(find.text('Safety Requirements'), findsOneWidget);

      mapCtrl.dispose();
    },
  );

  testWidgets('CleanupsTabScreen renders in Light and Dark themes', (
    tester,
  ) async {
    final api = _makeApi(
      MockClient(
        (_) async => http.Response(
          jsonEncode({'data': [_sampleProjectJson()]}),
          200,
        ),
      ),
    );
    final controller = CleanupsController(apiClient: api);
    await controller.initialize();

    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(body: CleanupsTabScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Community Cleanups'), findsOneWidget);
      expect(find.text('Apply / Volunteer'), findsOneWidget);
    }

    controller.dispose();
  });
}
