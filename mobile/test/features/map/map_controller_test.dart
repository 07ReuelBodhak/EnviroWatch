import 'dart:async';
import 'dart:convert';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/features/map/map_controller.dart';
import 'package:envirowatch/features/report/location_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

class _FakeLocationService implements LocationService {
  _FakeLocationService(this.fix);
  LocationFix? fix;

  @override
  Future<LocationFix?> getCurrentLocation() async => fix;
}

void main() {
  group('MapController', () {
    test('falls back to India geographic center when GPS is denied', () async {
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final controller = MapController(
        apiClient: api,
        locationService: _FakeLocationService(null),
      );

      final result = await controller.initialize();
      expect(result, isNull);
      expect(controller.initialCenter, const LatLng(20.5937, 78.9629));
      expect(controller.initialZoom, 5.0);
      expect(controller.hasInitializedLocation, isTrue);
      controller.dispose();
    });

    test('centers on user GPS at zoom 14 when available', () async {
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final controller = MapController(
        apiClient: api,
        locationService: _FakeLocationService(
          const LocationFix(latitude: 12.9716, longitude: 77.5946),
        ),
      );

      final result = await controller.initialize();
      expect(result, const LatLng(12.9716, 77.5946));
      expect(controller.initialCenter, const LatLng(12.9716, 77.5946));
      expect(controller.initialZoom, 14.0);
      controller.dispose();
    });

    test('skips API and sets requiresZoomIn when span exceeds 10 degrees', () async {
      var apiCalls = 0;
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((_) async {
          apiCalls++;
          return http.Response(
            jsonEncode({'data': [], 'meta': {'is_stale': false}}),
            200,
          );
        }),
      );
      final controller = MapController(
        apiClient: api,
        locationService: _FakeLocationService(null),
      );

      controller.onViewportChanged(
        minLat: 10.0,
        minLng: 70.0,
        maxLat: 25.0,
        maxLng: 85.0,
      );

      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(controller.requiresZoomIn, isTrue);
      expect(apiCalls, 0);
      expect(controller.hotspots, isEmpty);
      expect(controller.reports, isEmpty);
      controller.dispose();
    });

    test('debounces viewport changes and discards out-of-order responses', () async {
      final completer1 = Completer<http.Response>();
      final completer2 = Completer<http.Response>();
      var callCount = 0;

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((request) {
          callCount++;
          if (callCount == 1) return completer1.future;
          return completer2.future;
        }),
      );
      final controller = MapController(
        apiClient: api,
        locationService: _FakeLocationService(null),
      );

      controller.onViewportChanged(
        minLat: 19.0,
        minLng: 72.8,
        maxLat: 19.2,
        maxLng: 73.0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(callCount, 1);

      // Trigger a second viewport change while first is still in flight.
      controller.onViewportChanged(
        minLat: 19.1,
        minLng: 72.85,
        maxLat: 19.3,
        maxLng: 73.05,
      );
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(callCount, 2);

      // Complete second request first with newer data.
      completer2.complete(
        http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'rep-new',
                'feature_type': 'report',
                'public_location': {'latitude': 19.2, 'longitude': 72.9},
                'category': 'stagnant_water',
                'status': 'submitted',
                'observed_at': '2026-12-06T08:00:00Z',
              },
            ],
            'meta': {'is_stale': false},
          }),
          200,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.reports.map((r) => r.id), ['rep-new']);

      // Now complete stale first request; it must be discarded.
      completer1.complete(
        http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'rep-stale',
                'feature_type': 'report',
                'public_location': {'latitude': 19.1, 'longitude': 72.85},
                'category': 'open_sewage',
                'status': 'submitted',
                'observed_at': '2026-12-06T07:00:00Z',
              },
            ],
            'meta': {'is_stale': false},
          }),
          200,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.reports.map((r) => r.id), ['rep-new']);
      controller.dispose();
    });

    test('filter toggles trigger fetch and retry recovers from error', () async {
      var failNext = true;
      String? lastCategories;
      String? lastPriorities;

      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((request) async {
          lastCategories = request.url.queryParameters['categories'];
          lastPriorities = request.url.queryParameters['priorities'];
          if (failNext) {
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 'INTERNAL_ERROR',
                  'message': 'Temporary outage',
                  'details': {},
                },
              }),
              500,
            );
          }
          return http.Response(
            jsonEncode({'data': [], 'meta': {'is_stale': false}}),
            200,
          );
        }),
      );
      final controller = MapController(
        apiClient: api,
        locationService: _FakeLocationService(null),
      );

      controller.onViewportChanged(
        minLat: 19.0,
        minLng: 72.8,
        maxLat: 19.2,
        maxLng: 73.0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(controller.errorMessage, 'Temporary outage');

      failNext = false;
      controller.toggleCategory('stagnant_water');
      controller.togglePriority('high');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(controller.errorMessage, isNull);
      expect(lastCategories, 'stagnant_water');
      expect(lastPriorities, 'high');
      controller.dispose();
    });
  });
}
