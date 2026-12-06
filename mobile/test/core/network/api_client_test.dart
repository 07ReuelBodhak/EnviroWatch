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
  });
}
