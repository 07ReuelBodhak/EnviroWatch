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
  });
}
