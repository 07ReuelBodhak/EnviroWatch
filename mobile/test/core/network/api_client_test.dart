import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ApiClient', () {
    test('getProfile returns UserProfile on 200', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'http://localhost:8000/api/v1/profile');
        expect(request.headers['Authorization'], 'Bearer token-1');
        return http.Response(
          jsonEncode({
            'id': 'user-1',
            'username': 'priya_nair',
            'display_name': 'Priya Nair',
          }),
          200,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000/',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: client,
      );

      final profile = await api.getProfile();
      expect(profile, isNotNull);
      expect(profile!.id, 'user-1');
      expect(profile.username, 'priya_nair');
      expect(profile.displayName, 'Priya Nair');
    });

    test('getProfile returns null on 404 RESOURCE_NOT_FOUND', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'RESOURCE_NOT_FOUND',
              'message': 'Profile not found',
              'details': {},
            },
          }),
          404,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: client,
      );

      final profile = await api.getProfile();
      expect(profile, isNull);
    });

    test('retries once after 401 when refreshSession returns new token', () async {
      var callCount = 0;
      var refreshCount = 0;
      final client = MockClient((request) async {
        callCount++;
        if (callCount == 1) {
          expect(request.headers['Authorization'], 'Bearer expired-token');
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'AUTH_REQUIRED',
                'message': 'Token expired',
                'details': {},
              },
            }),
            401,
          );
        }
        expect(request.headers['Authorization'], 'Bearer fresh-token');
        return http.Response(
          jsonEncode({'id': 'user-1', 'username': 'arjun_k'}),
          200,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'expired-token',
        refreshSession: () async {
          refreshCount++;
          return 'fresh-token';
        },
        httpClient: client,
      );

      final profile = await api.getProfile();
      expect(callCount, 2);
      expect(refreshCount, 1);
      expect(profile?.username, 'arjun_k');
    });

    test('does not retry more than once when second request also returns 401', () async {
      var callCount = 0;
      var refreshCount = 0;
      final client = MockClient((request) async {
        callCount++;
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'AUTH_REQUIRED',
              'message': 'Still unauthorized',
              'details': {},
            },
          }),
          401,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'expired-token',
        refreshSession: () async {
          refreshCount++;
          return 'fresh-token';
        },
        httpClient: client,
      );

      await expectLater(
        api.getProfile(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.code, 'code', 'AUTH_REQUIRED')
              .having((e) => e.message, 'message', 'Still unauthorized'),
        ),
      );
      expect(callCount, 2);
      expect(refreshCount, 1);
    });

    test('parses 409 REPORT_CONFLICT error envelope on upsertProfile', () async {
      final client = MockClient((request) async {
        expect(request.method, 'PUT');
        expect(jsonDecode(request.body), {
          'username': 'taken_name',
          'display_name': 'Taken',
        });
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'REPORT_CONFLICT',
              'message': 'Username already taken',
              'details': {'field': 'username'},
            },
          }),
          409,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'valid-token',
        refreshSession: () async => null,
        httpClient: client,
      );

      await expectLater(
        api.upsertProfile(username: 'taken_name', displayName: 'Taken'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.code, 'code', 'REPORT_CONFLICT')
              .having((e) => e.message, 'message', 'Username already taken'),
        ),
      );
    });

    test('maps SocketException and TimeoutException to NETWORK ApiException', () async {
      final offlineClient = MockClient((_) async {
        throw const SocketException('No route to host');
      });
      final offlineApi = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'valid-token',
        refreshSession: () async => null,
        httpClient: offlineClient,
      );

      await expectLater(
        offlineApi.getProfile(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 0)
              .having((e) => e.code, 'code', 'NETWORK_UNAVAILABLE'),
        ),
      );

      final timeoutClient = MockClient((_) async {
        throw TimeoutException('Timed out');
      });
      final timeoutApi = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'valid-token',
        refreshSession: () async => null,
        httpClient: timeoutClient,
      );

      await expectLater(
        timeoutApi.getProfile(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 0)
              .having((e) => e.code, 'code', 'NETWORK_TIMEOUT'),
        ),
      );
    });

    test('sendMultipartWithAuth builds a fresh MultipartRequest on 401 retry', () async {
      var buildCount = 0;
      var sendCount = 0;
      final builtRequests = <http.MultipartRequest>[];

      final client = MockClient.streaming((request, bodyStream) async {
        sendCount++;
        await bodyStream.drain<void>();
        if (sendCount == 1) {
          expect(request.headers['Authorization'], 'Bearer expired-token');
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(
                jsonEncode({
                  'error': {
                    'code': 'AUTH_REQUIRED',
                    'message': 'Expired',
                    'details': {},
                  },
                }),
              ),
            ),
            401,
          );
        }
        expect(request.headers['Authorization'], 'Bearer fresh-token');
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({'ok': true}))),
          200,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'expired-token',
        refreshSession: () async => 'fresh-token',
        httpClient: client,
      );

      final response = await api.sendMultipartWithAuth(() async {
        buildCount++;
        final req = http.MultipartRequest(
          'POST',
          Uri.parse('http://localhost:8000/api/v1/reports/analyze'),
        );
        req.fields['idempotency_key'] = 'key-1';
        builtRequests.add(req);
        return req;
      });

      expect(response.statusCode, 200);
      expect(buildCount, 2);
      expect(sendCount, 2);
      expect(identical(builtRequests[0], builtRequests[1]), isFalse);
    });

    test('parses Retry-After header on 429 AI_QUOTA_EXHAUSTED', () async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'AI_QUOTA_EXHAUSTED',
              'message': 'AI quota exceeded',
              'details': {},
            },
          }),
          429,
          headers: {'retry-after': '42'},
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'valid-token',
        refreshSession: () async => null,
        httpClient: client,
      );

      await expectLater(
        api.submitReport(
          reportId: 'r-1',
          idempotencyKey: 'k-1',
          category: 'stagnant_water',
          latitude: 18.52,
          longitude: 73.85,
          locationSource: 'gps',
          observedAtUtc: DateTime.utc(2026, 12, 6, 8),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 429)
              .having((e) => e.code, 'code', 'AI_QUOTA_EXHAUSTED')
              .having((e) => e.retryAfterSeconds, 'retryAfterSeconds', 42),
        ),
      );
    });

    test('analyzeReport handles processing_failed with null analysis', () async {
      final tempDir = await Directory.systemTemp.createTemp('ew_api_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final imageFile = File('${tempDir.path}/sample.jpg')
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);

      final client = MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        expect(request.url.path, '/api/v1/reports/analyze');
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              jsonEncode({
                'report_id': 'rep-failed-1',
                'status': 'processing_failed',
                'analysis': null,
              }),
            ),
          ),
          200,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'valid-token',
        refreshSession: () async => null,
        httpClient: client,
      );

      final result = await api.analyzeReport(
        imagePath: imageFile.path,
        latitude: 18.5074,
        longitude: 73.8077,
        locationSource: 'gps',
        locationAccuracyM: 12.0,
        observedAtUtc: DateTime.utc(2026, 12, 6, 8),
        idempotencyKey: 'idem-1',
      );

      expect(result.reportId, 'rep-failed-1');
      expect(result.status, 'processing_failed');
      expect(result.analysis, isNull);
    });

    test('getMapFeatures parses mixed hotspots & reports and sends filters', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/map/features');
        expect(request.url.queryParameters['min_lat'], '19.0');
        expect(request.url.queryParameters['min_lng'], '72.8');
        expect(request.url.queryParameters['max_lat'], '19.2');
        expect(request.url.queryParameters['max_lng'], '73.0');
        expect(
          request.url.queryParameters['categories'],
          'stagnant_water,open_sewage',
        );
        expect(request.url.queryParameters['priorities'], 'high,moderate');
        expect(request.url.queryParameters['hours'], '24');
        expect(request.url.queryParameters['limit'], '50');
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'hs-1',
                'feature_type': 'hotspot',
                'public_location': {'latitude': 19.08, 'longitude': 72.88},
                'extent_radius_m': 300,
                'priority': 'high',
                'report_count': 4,
                'categories': ['stagnant_water'],
                'last_updated_at': '2026-12-06T08:00:00Z',
                'is_inferred_zone': true,
              },
              {
                'id': 'rep-1',
                'feature_type': 'report',
                'public_location': {'latitude': 19.09, 'longitude': 72.89},
                'category': 'open_sewage',
                'status': 'submitted',
                'observed_at': '2026-12-06T07:30:00Z',
              },
            ],
            'meta': {'generated_at': '2026-12-06T08:05:00Z', 'is_stale': false},
          }),
          200,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: client,
      );

      final result = await api.getMapFeatures(
        minLat: 19.0,
        minLng: 72.8,
        maxLat: 19.2,
        maxLng: 73.0,
        categories: ['stagnant_water', 'open_sewage'],
        priorities: ['high', 'moderate'],
        hours: 24,
        limit: 50,
      );

      expect(result.hotspots, hasLength(1));
      expect(result.hotspots.first.id, 'hs-1');
      expect(result.hotspots.first.extentRadiusM, 300);
      expect(result.hotspots.first.priority, 'high');
      expect(result.hotspots.first.reportCount, 4);
      expect(result.reports, hasLength(1));
      expect(result.reports.first.id, 'rep-1');
      expect(result.reports.first.category, 'open_sewage');
      expect(result.isStale, isFalse);
    });

    test('getHotspotDetail parses detail DTO and handles 404', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/hotspots/hs-1') {
          return http.Response(
            jsonEncode({
              'id': 'hs-1',
              'status': 'active',
              'primary_category': 'stagnant_water',
              'public_location': {'latitude': 19.08, 'longitude': 72.88},
              'extent_radius_m': 300,
              'report_count': 4,
              'distinct_user_count': 3,
              'priority': 'insufficient_evidence',
              'rationale': 'Multiple stagnant water reports within 24h.',
              'limitations': ['No pathogen confirmation from photos.'],
              'report_ids': ['r1', 'r2', 'r3', 'r4'],
              'started_at': '2026-12-05T08:00:00Z',
              'last_observed_at': '2026-12-06T08:00:00Z',
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'RESOURCE_NOT_FOUND',
              'message': 'Hotspot not found.',
              'details': {},
            },
          }),
          404,
        );
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: client,
      );

      final detail = await api.getHotspotDetail('hs-1');
      expect(detail.id, 'hs-1');
      expect(detail.distinctUserCount, 3);
      expect(detail.priority, 'insufficient_evidence');
      expect(detail.limitations, ['No pathogen confirmation from photos.']);

      expect(
        () => api.getHotspotDetail('missing'),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });

    test('listAlerts, markAlertRead, getAlertPreferences, updateAlertPreferences', () async {
      final client = MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/v1/alerts') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'al-1',
                  'cluster_id': 'cl-1',
                  'assessment_id': 'as-1',
                  'title': 'High Risk Zone Nearby',
                  'body': '3 reports of stagnant water.',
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
              'title': 'High Risk Zone Nearby',
              'body': '3 reports of stagnant water.',
              'status': 'read',
              'created_at': '2026-12-06T08:00:00Z',
              'read_at': '2026-12-06T08:10:00Z',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/alerts/preferences') {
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
        }
        if (request.method == 'PATCH' &&
            request.url.path == '/api/v1/alerts/preferences') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['alerts_enabled'], true);
          expect(body['home_latitude'], 19.076);
          expect(body['home_longitude'], 72.8777);
          expect(body['radius_m'], 3500);
          expect(body['categories'], ['stagnant_water']);
          return http.Response(
            jsonEncode({
              'user_id': 'u-1',
              'alerts_enabled': true,
              'home_location_approx': {'latitude': 19.08, 'longitude': 72.88},
              'radius_m': 3500,
              'categories': ['stagnant_water'],
              'updated_at': '2026-12-06T08:15:00Z',
            }),
            200,
          );
        }
        return http.Response('{}', 500);
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: client,
      );

      final alerts = await api.listAlerts();
      expect(alerts, hasLength(1));
      expect(alerts.first.isUnread, isTrue);

      final read = await api.markAlertRead('al-1');
      expect(read.isUnread, isFalse);
      expect(read.readAt, isNotNull);

      final prefs = await api.getAlertPreferences();
      expect(prefs.alertsEnabled, isFalse);
      expect(prefs.homeLocationApprox, isNull);

      final updated = await api.updateAlertPreferences(
        alertsEnabled: true,
        homeLatitude: 19.076,
        homeLongitude: 72.8777,
        radiusM: 3500,
        categories: ['stagnant_water'],
      );
      expect(updated.alertsEnabled, isTrue);
      expect(updated.homeLocationApprox?.latitude, 19.08);
      expect(updated.radiusM, 3500);
    });

    test('parses V2 ReportAnalysis, sends request_human_review, and parses hotspot remediation fields', () async {
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/v1/reports') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['request_human_review'], true);
          return http.Response(
            jsonEncode({
              'id': 'rep-v2',
              'status': 'pending_human_review',
              'category': 'open_sewage',
              'observed_at': '2026-12-06T08:00:00Z',
              'created_at': '2026-12-06T08:01:00Z',
            }),
            201,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/map/features') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'hs-v2',
                  'feature_type': 'hotspot',
                  'public_location': {'latitude': 19.08, 'longitude': 72.88},
                  'extent_radius_m': 250,
                  'priority': 'high',
                  'report_count': 4,
                  'categories': ['open_sewage'],
                  'last_updated_at': '2026-12-06T08:00:00Z',
                  'remediation_status': 'pending_reassessment',
                  'requires_reassessment': true,
                  'active_cleanup_project_id': 'cp-1',
                },
              ],
              'meta': {'is_stale': false},
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/v1/hotspots/hs-v2') {
          return http.Response(
            jsonEncode({
              'id': 'hs-v2',
              'status': 'active',
              'primary_category': 'open_sewage',
              'public_location': {'latitude': 19.08, 'longitude': 72.88},
              'extent_radius_m': 250,
              'report_count': 4,
              'distinct_user_count': 3,
              'priority': 'high',
              'rationale': 'Multiple open sewage reports.',
              'limitations': ['Visual observation only.'],
              'report_ids': ['r1', 'r2'],
              'started_at': '2026-12-05T08:00:00Z',
              'last_observed_at': '2026-12-06T08:00:00Z',
              'remediation_status': 'pending_reassessment',
              'requires_reassessment': true,
              'active_cleanup_project_id': 'cp-1',
            }),
            200,
          );
        }
        return http.Response('{}', 500);
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: client,
      );

      final v2Analysis = ReportAnalysis.fromJson({
        'schema_version': '2',
        'classification_status': 'classified',
        'reportability': 'uncertain',
        'hazard_certainty': 'visually_suspected_hazardous',
        'ai_confidence': 'low',
        'environmental_severity': 'high',
        'waste_regulatory_hint': 'suspected_hazardous',
        'requires_human_review': true,
        'screening_explanation': 'Suspected chemical drums near drain.',
        'observations': [
          {
            'category': 'open_sewage',
            'description': 'Leaking drums beside open drain.',
            'visual_evidence': ['rusted drums'],
            'uncertainty': 'Cannot confirm chemical composition.',
            'visible_material': 'rusted metal drums',
            'approximate_scale': 'moderate_pile',
            'improper_disposal_indicators': ['uncontained_leaking'],
            'exposure_pathways': ['storm_drain_runoff'],
            'hazardous_indicators': ['chemical_container_residue'],
          },
        ],
        'limitations': ['Visual inspection only.'],
      });

      expect(v2Analysis.schemaVersion, '2');
      expect(v2Analysis.reportability, 'uncertain');
      expect(v2Analysis.hazardCertainty, 'visually_suspected_hazardous');
      expect(v2Analysis.aiConfidence, 'low');
      expect(v2Analysis.environmentalSeverity, 'high');
      expect(v2Analysis.wasteRegulatoryHint, 'suspected_hazardous');
      expect(v2Analysis.requiresHumanReview, isTrue);
      expect(v2Analysis.screeningExplanation, contains('chemical drums'));
      expect(v2Analysis.observations.first.visibleMaterial, 'rusted metal drums');
      expect(v2Analysis.observations.first.approximateScale, 'moderate_pile');
      expect(
        v2Analysis.observations.first.hazardousIndicators,
        contains('chemical_container_residue'),
      );

      final v1Analysis = ReportAnalysis.fromJson({
        'schema_version': '1',
        'classification_status': 'classified',
        'observations': [],
        'limitations': ['Non-diagnostic'],
      });
      expect(v1Analysis.schemaVersion, '1');
      expect(v1Analysis.reportability, 'reportable');
      expect(v1Analysis.aiConfidence, 'high');

      final submitted = await api.submitReport(
        reportId: 'rep-v2',
        idempotencyKey: 'idem-v2',
        category: 'open_sewage',
        latitude: 19.08,
        longitude: 72.88,
        locationSource: 'gps',
        observedAtUtc: DateTime.parse('2026-12-06T08:00:00Z'),
        requestHumanReview: true,
      );
      expect(submitted.status, 'pending_human_review');

      final features = await api.getMapFeatures(
        minLat: 19.0,
        minLng: 72.8,
        maxLat: 19.2,
        maxLng: 73.0,
      );
      expect(features.hotspots.single.remediationStatus, 'pending_reassessment');
      expect(features.hotspots.single.requiresReassessment, isTrue);
      expect(features.hotspots.single.activeCleanupProjectId, 'cp-1');

      final detail = await api.getHotspotDetail('hs-v2');
      expect(detail.remediationStatus, 'pending_reassessment');
      expect(detail.requiresReassessment, isTrue);
      expect(detail.activeCleanupProjectId, 'cp-1');
    });

    test('cleanup and NGO verification endpoints parse and serialize contracts', () async {
      final projectJson = {
        'id': 'cp-1',
        'cluster_id': 'cl-1',
        'ngo_id': 'ngo-1',
        'ngo_name': 'Riverkeepers Trust',
        'title': 'Drainage Desilting Drive',
        'public_location': {'latitude': 19.08, 'longitude': 72.88},
        'scheduled_start': '2026-12-10T07:30:00Z',
        'scheduled_end': '2026-12-10T11:30:00Z',
        'safety_requirements': 'Gloves, boots, and mask required.',
        'participant_roles': [
          {
            'role_name': 'Field Crew',
            'compensation_terms': 'Fixed 4-hr shift stipend - Safety gear provided',
            'shift_stipend_inr': 500,
          },
        ],
        'budget_inr': 12000,
        'funding_status': 'approved',
        'project_status': 'open',
        'overlap_review_required': false,
        'remediation_status': 'scheduled',
        'user_is_original_reporter': true,
        'created_at': '2026-12-06T08:00:00Z',
      };

      final client = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/api/v1/cleanups') {
          return http.Response(jsonEncode({'data': [projectJson]}), 200);
        }
        if (request.method == 'GET' && path == '/api/v1/cleanups/cp-1') {
          return http.Response(jsonEncode(projectJson), 200);
        }
        if (request.method == 'POST' && path == '/api/v1/cleanups/cp-1/apply') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['role_name'], 'Field Crew');
          expect(body['participation_type'], 'volunteer_unpaid');
          return http.Response(
            jsonEncode({
              'id': 'app-1',
              'project_id': 'cp-1',
              'user_id': 'u-1',
              'role_name': 'Field Crew',
              'participation_type': 'volunteer_unpaid',
              'status': 'applied',
              'is_original_reporter': true,
              'created_at': '2026-12-06T09:00:00Z',
            }),
            201,
          );
        }
        if (request.method == 'POST' && path == '/api/v1/reports/rep-1/verify') {
          return http.Response(
            jsonEncode({
              'report_id': 'rep-1',
              'status': 'verified',
              'decision': 'verified',
              'cluster_id': 'cl-1',
            }),
            200,
          );
        }
        if (request.method == 'POST' && path == '/api/v1/cleanups') {
          return http.Response(jsonEncode(projectJson), 201);
        }
        if (request.method == 'POST' &&
            path == '/api/v1/cleanups/cp-1/approve-funding') {
          return http.Response(jsonEncode(projectJson), 200);
        }
        if (request.method == 'PATCH' &&
            path == '/api/v1/cleanups/cp-1/applications/app-1') {
          return http.Response(
            jsonEncode({
              'id': 'app-1',
              'project_id': 'cp-1',
              'user_id': 'u-1',
              'role_name': 'Field Crew',
              'participation_type': 'volunteer_unpaid',
              'status': 'selected',
              'is_original_reporter': true,
              'created_at': '2026-12-06T09:00:00Z',
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            path == '/api/v1/cleanups/cp-1/attendance') {
          return http.Response(
            jsonEncode({
              'id': 'att-1',
              'application_id': 'app-1',
              'project_id': 'cp-1',
              'user_id': 'u-1',
              'verified_hours': 4.0,
              'training_completed': true,
              'certificate_issued': true,
              'verified_by_supervisor_id': 'sup-1',
              'compensation_status': 'not_applicable',
              'payout_amount_inr': 0.0,
              'payout_reference': null,
              'created_at': '2026-12-10T12:00:00Z',
            }),
            201,
          );
        }
        if (request.method == 'POST' &&
            path == '/api/v1/cleanups/cp-1/complete') {
          return http.Response(
            jsonEncode({
              'project_id': 'cp-1',
              'cluster_id': 'cl-1',
              'project_status': 'completed',
              'remediation_status': 'pending_reassessment',
              'requires_reassessment': true,
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'valid-token',
        refreshSession: () async => null,
        httpClient: client,
      );

      final list = await api.listCleanups();
      expect(list.single.id, 'cp-1');
      expect(list.single.userIsOriginalReporter, isTrue);

      final detail = await api.getCleanupDetail('cp-1');
      expect(detail.ngoName, 'Riverkeepers Trust');

      final app = await api.applyForCleanup(
        projectId: 'cp-1',
        roleName: 'Field Crew',
        participationType: 'volunteer_unpaid',
      );
      expect(app.status, 'applied');
      expect(app.isOriginalReporter, isTrue);

      final verified = await api.verifyReport(
        reportId: 'rep-1',
        decision: 'verified',
        inspectionNotes: 'Confirmed on site',
      );
      expect(verified.decision, 'verified');
      expect(verified.clusterId, 'cl-1');

      final created = await api.createCleanupProject(
        clusterId: 'cl-1',
        ngoId: 'ngo-1',
        title: 'Drainage Desilting Drive',
        scheduledStart: DateTime.utc(2026, 12, 10, 7, 30),
        scheduledEnd: DateTime.utc(2026, 12, 10, 11, 30),
        safetyRequirements: 'Gloves, boots, and mask required.',
        budgetInr: 12000,
      );
      expect(created.id, 'cp-1');

      final funded = await api.approveCleanupFunding('cp-1');
      expect(funded.fundingStatus, 'approved');

      final decided = await api.decideCleanupApplication(
        projectId: 'cp-1',
        applicationId: 'app-1',
        status: 'selected',
      );
      expect(decided.status, 'selected');

      final attendance = await api.recordCleanupAttendance(
        projectId: 'cp-1',
        applicationId: 'app-1',
        verifiedHours: 4.0,
        trainingCompleted: true,
        certificateIssued: true,
        compensationStatus: 'not_applicable',
        payoutAmountInr: 0,
      );
      expect(attendance.verifiedHours, 4.0);
      expect(attendance.certificateIssued, isTrue);

      final completed = await api.completeCleanupProject(
        projectId: 'cp-1',
        completionNotes: 'Drainage cleared',
        wasteHandoverSummary: 'Handed to municipal transfer station',
      );
      expect(completed.projectStatus, 'completed');
      expect(completed.requiresReassessment, isTrue);
    });

    test('parses profile dashboard, avatar, appeal, delete, cancel, and ACCOUNT_RESTRICTED', () async {
      final futureExpiry = DateTime.now().toUtc().add(const Duration(days: 2));
      final client = MockClient((request) async {
        if (request.url.path == '/api/v1/profile/dashboard' &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'profile': {
                'user_id': 'u-1',
                'username': 'alex_morgan',
                'display_name': 'Alex Morgan',
                'avatar_url': 'https://example.com/avatar.jpg',
                'is_deleted': false,
                'created_at': '2026-12-01T00:00:00Z',
              },
              'stats': {
                'verified_reports_count': 12,
                'completed_cleanups_count': 4,
                'total_verified_hours': 16.0,
                'earned_badges_count': 3,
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
                  'earned_at': null,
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
                  'cluster_id': 'hs-1',
                },
              ],
              'ngo_history': [
                {
                  'project_id': 'cp-1',
                  'project_title': 'Canal Cleanup',
                  'ngo_name': 'CleanRiver NGO',
                  'project_status': 'completed',
                  'application_status': 'completed',
                  'participation_type': 'volunteer_unpaid',
                  'role_name': 'Cleanup Volunteer',
                  'verified_hours': 4.0,
                  'training_completed': true,
                  'training_code': 'TRN-101',
                  'certificate_issued': true,
                  'compensation_status': 'not_applicable',
                  'payout_amount_inr': 0.0,
                  'scheduled_start': '2026-12-03T08:00:00Z',
                  'scheduled_end': '2026-12-03T12:00:00Z',
                },
              ],
              'active_restriction': {
                'id': 'res-1',
                'violation_number': 1,
                'reason': 'Repeated duplicate report submissions',
                'restricted_from': '2026-12-06T00:00:00Z',
                'restricted_until': futureExpiry.toIso8601String(),
                'manual_review_required': false,
                'status': 'active',
                'appeal_status': null,
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/profile/avatar' &&
            request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'avatar_storage_path': 'avatars/u-1/avatar.jpg',
              'avatar_url': 'https://example.com/new-avatar.jpg',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/profile/avatar' &&
            request.method == 'DELETE') {
          return http.Response(jsonEncode({'deleted': true}), 200);
        }
        if (request.url.path == '/api/v1/restrictions/res-1/appeal' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['appeal_reason'], 'Photo was taken at a different site.');
          return http.Response(
            jsonEncode({
              'id': 'app-1',
              'restriction_id': 'res-1',
              'user_id': 'u-1',
              'appeal_reason': body['appeal_reason'],
              'status': 'pending',
              'created_at': '2026-12-06T12:00:00Z',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/cleanups/cp-1/cancel' &&
            request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'id': 'ca-1',
              'project_id': 'cp-1',
              'user_id': 'u-1',
              'role_name': 'Cleanup Volunteer',
              'participation_type': 'volunteer_unpaid',
              'status': 'cancelled',
              'is_original_reporter': false,
              'created_at': '2026-12-06T12:00:00Z',
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/profile/delete' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['password'], 'secret123');
          expect(body['confirmation'], 'DELETE');
          return http.Response(
            jsonEncode({
              'user_id': 'u-1',
              'anonymized_username': 'deleted_user_1234',
              'auth_deleted': true,
              'avatar_deleted': true,
              'deleted_at': '2026-12-06T12:00:00Z',
              'idempotent': false,
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/reports' && request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'ACCOUNT_RESTRICTED',
                'message': 'Account action temporarily restricted.',
                'details': {
                  'restriction_id': 'res-1',
                  'reason': 'Repeated duplicate report submissions',
                  'restricted_until': futureExpiry.toIso8601String(),
                  'blocked_action': 'report_submit',
                  'appeal_status': 'pending',
                },
              },
            }),
            403,
          );
        }
        return http.Response('Not found', 404);
      });

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: client,
      );

      final dashboard = await api.getProfileDashboard();
      expect(dashboard.profile.username, 'alex_morgan');
      expect(dashboard.profile.avatarUrl, 'https://example.com/avatar.jpg');
      expect(dashboard.stats.verifiedReportsCount, 12);
      expect(dashboard.stats.completedCleanupsCount, 4);
      expect(dashboard.stats.totalVerifiedHours, 16.0);
      expect(dashboard.badges, hasLength(2));
      expect(dashboard.myReports, hasLength(1));
      expect(dashboard.ngoHistory, hasLength(1));
      expect(dashboard.certificates, hasLength(1));
      expect(dashboard.certificates.first.trainingCode, 'TRN-101');
      expect(dashboard.activeRestriction?.isCurrentlyActive, isTrue);

      final avatar = await api.uploadProfileAvatar([1, 2, 3], 'avatar.jpg');
      expect(avatar.avatarUrl, 'https://example.com/new-avatar.jpg');

      final deletedAvatar = await api.deleteProfileAvatar();
      expect(deletedAvatar, isTrue);

      final appeal = await api.submitRestrictionAppeal(
        restrictionId: 'res-1',
        appealReason: 'Photo was taken at a different site.',
      );
      expect(appeal.status, 'pending');

      final cancelled = await api.cancelCleanupApplication('cp-1');
      expect(cancelled.status, 'cancelled');

      final deletedAccount = await api.deleteAccount(
        password: 'secret123',
        confirmation: 'DELETE',
      );
      expect(deletedAccount.authDeleted, isTrue);
      expect(deletedAccount.anonymizedUsername, 'deleted_user_1234');

      await expectLater(
        () => api.submitReport(
          reportId: 'rep-1',
          idempotencyKey: 'key-1',
          latitude: 19.08,
          longitude: 72.88,
          locationSource: 'gps',
          observedAtUtc: DateTime.utc(2026, 12, 6, 10),
          category: 'stagnant_water',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isAccountRestricted, 'isAccountRestricted', true)
              .having((e) => e.restrictionId, 'restrictionId', 'res-1')
              .having(
                (e) => e.restrictionReason,
                'restrictionReason',
                'Repeated duplicate report submissions',
              )
              .having((e) => e.blockedAction, 'blockedAction', 'report_submit')
              .having((e) => e.appealStatus, 'appealStatus', 'pending')
              .having((e) => e.restrictedUntil, 'restrictedUntil', isNotNull),
        ),
      );
    });
  });
}
