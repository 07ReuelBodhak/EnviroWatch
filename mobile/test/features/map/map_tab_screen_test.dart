import 'dart:convert';
import 'dart:typed_data';

import 'package:envirowatch/core/network/api_client.dart';
import 'package:envirowatch/core/theme/app_theme.dart';
import 'package:envirowatch/features/map/hotspot_detail_sheet.dart';
import 'package:envirowatch/features/map/map_controller.dart';
import 'package:envirowatch/features/map/map_tab_screen.dart';
import 'package:envirowatch/features/report/location_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _transparent1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _FakeTileProvider extends fm.TileProvider {
  @override
  ImageProvider getImage(fm.TileCoordinates coordinates, fm.TileLayer options) {
    return MemoryImage(_transparent1x1Png);
  }
}

class _FakeLocationService implements LocationService {
  _FakeLocationService(this.fix);
  final LocationFix? fix;

  @override
  Future<LocationFix?> getCurrentLocation() async => fix;
}

void main() {
  group('MapTabScreen & HotspotDetailSheet', () {
    testWidgets('renders OSM attribution, hotspot vs report markers, and HotspotDetailSheet', (
      tester,
    ) async {
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/map/features') {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'hs-1',
                    'feature_type': 'hotspot',
                    'public_location': {'latitude': 19.08, 'longitude': 72.88},
                    'extent_radius_m': 300,
                    'priority': 'insufficient_evidence',
                    'report_count': 3,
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
                'meta': {'is_stale': false},
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/hotspots/hs-1') {
            return http.Response(
              jsonEncode({
                'id': 'hs-1',
                'status': 'active',
                'primary_category': 'stagnant_water',
                'public_location': {'latitude': 19.08, 'longitude': 72.88},
                'extent_radius_m': 300,
                'report_count': 3,
                'distinct_user_count': 2,
                'priority': 'insufficient_evidence',
                'rationale':
                    'Three stagnant water reports within 300m in 24 hours.',
                'limitations': [
                  'Photos do not confirm disease vectors or pathogens.',
                ],
                'report_ids': ['r1', 'r2', 'r3'],
                'started_at': '2026-12-05T08:00:00Z',
                'last_observed_at': '2026-12-06T08:00:00Z',
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final controller = MapController(
        apiClient: api,
        locationService: _FakeLocationService(
          const LocationFix(latitude: 19.08, longitude: 72.88),
        ),
      );
      await controller.initialize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: MapTabScreen(
              controller: controller,
              tileProvider: _FakeTileProvider(),
            ),
          ),
        ),
      );

      // Allow debounce timer (350ms) + async fetch to settle.
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      expect(find.byKey(const Key('hotspot_marker_hs-1')), findsOneWidget);
      expect(find.byKey(const Key('report_marker_rep-1')), findsOneWidget);

      await tester.tap(find.byKey(const Key('hotspot_marker_hs-1')));
      await tester.pumpAndSettle();

      expect(find.text('Insufficient Data'), findsWidgets);
      expect(
        find.text('Three stagnant water reports within 300m in 24 hours.'),
        findsOneWidget,
      );
      expect(
        find.text('Photos do not confirm disease vectors or pathogens.'),
        findsOneWidget,
      );
      controller.dispose();
    });

    testWidgets('shows zoom-in banner when span > 10 degrees and error/retry on failure', (
      tester,
    ) async {
      var shouldFail = true;
      final api = ApiClient(
        baseUrl: 'http://localhost:8000',
        getAccessToken: () async => 'token-1',
        refreshSession: () async => null,
        httpClient: MockClient((request) async {
          if (shouldFail) {
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 'INTERNAL_ERROR',
                  'message': 'Server unavailable',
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

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: MapTabScreen(
              controller: controller,
              tileProvider: _FakeTileProvider(),
            ),
          ),
        ),
      );
      await tester.pump();

      // At India zoom (5.0), span > 10 degrees -> shows zoom-in banner.
      expect(find.byKey(const Key('map_zoom_in_banner')), findsOneWidget);

      // Simulate zooming into a smaller regional viewport that fails initially.
      controller.onViewportChanged(
        minLat: 19.0,
        minLng: 72.8,
        maxLat: 19.2,
        maxLng: 73.0,
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('map_error_banner')), findsOneWidget);
      expect(find.text('Server unavailable'), findsOneWidget);

      // Retry succeeds with empty state pill.
      shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('map_empty_pill')), findsOneWidget);
      controller.dispose();
    });

    testWidgets(
      'HotspotDetailSheet renders remediationStatus pill and requiresReassessment notice',
      (tester) async {
        final api = ApiClient(
          baseUrl: 'http://localhost:8000',
          getAccessToken: () async => 'token-1',
          refreshSession: () async => null,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v1/hotspots/hs-reassess') {
              return http.Response(
                jsonEncode({
                  'id': 'hs-reassess',
                  'status': 'active',
                  'primary_category': 'garbage_accumulation',
                  'public_location': {'latitude': 19.08, 'longitude': 72.88},
                  'extent_radius_m': 200,
                  'report_count': 5,
                  'distinct_user_count': 4,
                  'priority': 'moderate',
                  'rationale': 'Cleanup completed; awaiting field reassessment.',
                  'limitations': ['Post-cleanup verification pending.'],
                  'report_ids': ['r1', 'r2'],
                  'started_at': '2026-12-05T08:00:00Z',
                  'last_observed_at': '2026-12-06T08:00:00Z',
                  'remediation_status': 'pending_reassessment',
                  'requires_reassessment': true,
                }),
                200,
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

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () => showHotspotDetailSheet(
                      context: context,
                      controller: controller,
                      hotspotId: 'hs-reassess',
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Pending Reassessment'), findsOneWidget);
        expect(
          find.byKey(const Key('reassessment_required_notice')),
          findsOneWidget,
        );
        expect(
          find.text('Assessment Requires Reassessment'),
          findsOneWidget,
        );
        controller.dispose();
      },
    );
  });
}
