import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Structured API exception matching the backend `{ "error": { ... } }` envelope.
class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.details,
    this.retryAfterSeconds,
  });

  final int statusCode;
  final String code;
  final String message;
  final Map<String, dynamic>? details;
  final int? retryAfterSeconds;

  bool get isNetworkOrServerError => statusCode == 0 || statusCode >= 500;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

/// Authenticated user profile returned by `/api/v1/profile`.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    this.displayName,
  });

  final String id;
  final String username;
  final String? displayName;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['user_id'] ?? json['id'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      displayName: json['display_name'] as String?,
    );
  }
}

/// Single AI observation returned inside [ReportAnalysis].
class ReportObservation {
  const ReportObservation({
    required this.category,
    required this.description,
    required this.visualEvidence,
    required this.uncertainty,
  });

  final String category;
  final String description;
  final List<String> visualEvidence;
  final String uncertainty;

  factory ReportObservation.fromJson(Map<String, dynamic> json) {
    final evidenceRaw = json['visual_evidence'];
    return ReportObservation(
      category: (json['category'] ?? 'other_uncertain').toString(),
      description: (json['description'] ?? '').toString(),
      visualEvidence: evidenceRaw is List
          ? evidenceRaw.map((e) => e.toString()).toList()
          : const <String>[],
      uncertainty: (json['uncertainty'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'category': category,
    'description': description,
    'visual_evidence': visualEvidence,
    'uncertainty': uncertainty,
  };
}

/// Non-diagnostic AI analysis payload returned by `POST /api/v1/reports/analyze`.
class ReportAnalysis {
  const ReportAnalysis({
    required this.schemaVersion,
    required this.classificationStatus,
    required this.observations,
    required this.limitations,
  });

  final String schemaVersion;
  final String classificationStatus;
  final List<ReportObservation> observations;
  final List<String> limitations;

  String? get primaryCategory =>
      observations.isNotEmpty ? observations.first.category : null;

  String? get primaryDescription =>
      observations.isNotEmpty ? observations.first.description : null;

  factory ReportAnalysis.fromJson(Map<String, dynamic> json) {
    final obsRaw = json['observations'];
    final limRaw = json['limitations'];
    return ReportAnalysis(
      schemaVersion: (json['schema_version'] ?? '1').toString(),
      classificationStatus: (json['classification_status'] ?? 'uncertain')
          .toString(),
      observations: obsRaw is List
          ? obsRaw
                .whereType<Map<String, dynamic>>()
                .map(ReportObservation.fromJson)
                .toList()
          : const <ReportObservation>[],
      limitations: limRaw is List
          ? limRaw.map((e) => e.toString()).toList()
          : const <String>[],
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schema_version': schemaVersion,
    'classification_status': classificationStatus,
    'observations': observations.map((e) => e.toJson()).toList(),
    'limitations': limitations,
  };
}

/// Response returned by `POST /api/v1/reports/analyze`.
class AnalyzeReportResponse {
  const AnalyzeReportResponse({
    required this.reportId,
    required this.status,
    this.analysis,
  });

  final String reportId;
  final String status;
  final ReportAnalysis? analysis;

  factory AnalyzeReportResponse.fromJson(Map<String, dynamic> json) {
    final analysisRaw = json['analysis'];
    return AnalyzeReportResponse(
      reportId: (json['report_id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      analysis: analysisRaw is Map<String, dynamic>
          ? ReportAnalysis.fromJson(analysisRaw)
          : null,
    );
  }
}

/// Response returned by `POST /api/v1/reports`.
class SubmitReportResponse {
  const SubmitReportResponse({
    required this.id,
    required this.status,
    required this.category,
    this.publicLatitude,
    this.publicLongitude,
    required this.observedAt,
    required this.createdAt,
    this.clusterId,
  });

  final String id;
  final String status;
  final String category;
  final double? publicLatitude;
  final double? publicLongitude;
  final String observedAt;
  final String createdAt;
  final String? clusterId;

  factory SubmitReportResponse.fromJson(Map<String, dynamic> json) {
    final publicLoc = json['public_location'];
    double? lat;
    double? lng;
    if (publicLoc is Map<String, dynamic>) {
      lat = (publicLoc['latitude'] as num?)?.toDouble();
      lng = (publicLoc['longitude'] as num?)?.toDouble();
    }
    return SubmitReportResponse(
      id: (json['id'] ?? '').toString(),
      status: (json['status'] ?? 'submitted').toString(),
      category: (json['category'] ?? '').toString(),
      publicLatitude: lat,
      publicLongitude: lng,
      observedAt: (json['observed_at'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      clusterId: json['cluster_id'] as String?,
    );
  }
}

/// Generalized public coordinates returned by map, hotspot, and alert endpoints.
class MapPublicLocation {
  const MapPublicLocation({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  factory MapPublicLocation.fromJson(Map<String, dynamic> json) {
    return MapPublicLocation(
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// Public-safe individual report marker for map viewport (`GET /api/v1/map/features`).
class MapReportFeature {
  const MapReportFeature({
    required this.id,
    required this.publicLocation,
    required this.category,
    required this.status,
    required this.observedAt,
  });

  final String id;
  final MapPublicLocation publicLocation;
  final String category;
  final String status;
  final DateTime observedAt;

  factory MapReportFeature.fromJson(Map<String, dynamic> json) {
    final locRaw = json['public_location'];
    return MapReportFeature(
      id: (json['id'] ?? '').toString(),
      publicLocation: locRaw is Map<String, dynamic>
          ? MapPublicLocation.fromJson(locRaw)
          : const MapPublicLocation(latitude: 0.0, longitude: 0.0),
      category: (json['category'] ?? 'other_uncertain').toString(),
      status: (json['status'] ?? '').toString(),
      observedAt:
          DateTime.tryParse((json['observed_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Public-safe inferred hotspot/risk-zone feature (`GET /api/v1/map/features`).
class MapHotspotFeature {
  const MapHotspotFeature({
    required this.id,
    required this.publicLocation,
    required this.extentRadiusM,
    required this.priority,
    required this.reportCount,
    required this.categories,
    required this.lastUpdatedAt,
  });

  final String id;
  final MapPublicLocation publicLocation;
  final int extentRadiusM;
  final String priority;
  final int reportCount;
  final List<String> categories;
  final DateTime lastUpdatedAt;

  factory MapHotspotFeature.fromJson(Map<String, dynamic> json) {
    final locRaw = json['public_location'];
    final catsRaw = json['categories'];
    return MapHotspotFeature(
      id: (json['id'] ?? '').toString(),
      publicLocation: locRaw is Map<String, dynamic>
          ? MapPublicLocation.fromJson(locRaw)
          : const MapPublicLocation(latitude: 0.0, longitude: 0.0),
      extentRadiusM: (json['extent_radius_m'] as num?)?.toInt() ?? 0,
      priority: (json['priority'] ?? 'insufficient_evidence').toString(),
      reportCount: (json['report_count'] as num?)?.toInt() ?? 0,
      categories: catsRaw is List
          ? catsRaw.map((e) => e.toString()).toList()
          : const <String>[],
      lastUpdatedAt:
          DateTime.tryParse((json['last_updated_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Combined viewport response for `GET /api/v1/map/features`.
class MapFeaturesResult {
  const MapFeaturesResult({
    required this.hotspots,
    required this.reports,
    this.generatedAt,
    this.isStale = false,
  });

  final List<MapHotspotFeature> hotspots;
  final List<MapReportFeature> reports;
  final DateTime? generatedAt;
  final bool isStale;

  factory MapFeaturesResult.fromJson(Map<String, dynamic> json) {
    final hotspots = <MapHotspotFeature>[];
    final reports = <MapReportFeature>[];
    final dataRaw = json['data'];
    if (dataRaw is List) {
      for (final item in dataRaw.whereType<Map<String, dynamic>>()) {
        final featureType = item['feature_type']?.toString();
        if (featureType == 'hotspot') {
          hotspots.add(MapHotspotFeature.fromJson(item));
        } else if (featureType == 'report') {
          reports.add(MapReportFeature.fromJson(item));
        }
      }
    }
    final metaRaw = json['meta'];
    DateTime? generatedAt;
    var isStale = false;
    if (metaRaw is Map<String, dynamic>) {
      final rawGen = metaRaw['generated_at']?.toString();
      if (rawGen != null) generatedAt = DateTime.tryParse(rawGen);
      isStale = metaRaw['is_stale'] == true;
    }
    return MapFeaturesResult(
      hotspots: hotspots,
      reports: reports,
      generatedAt: generatedAt,
      isStale: isStale,
    );
  }
}

/// Public-safe hotspot detail DTO for `GET /api/v1/hotspots/{hotspotId}`.
class HotspotDetail {
  const HotspotDetail({
    required this.id,
    required this.status,
    required this.primaryCategory,
    required this.publicLocation,
    required this.extentRadiusM,
    required this.reportCount,
    required this.distinctUserCount,
    required this.priority,
    required this.rationale,
    required this.limitations,
    required this.reportIds,
    required this.startedAt,
    required this.lastObservedAt,
  });

  final String id;
  final String status;
  final String primaryCategory;
  final MapPublicLocation publicLocation;
  final int extentRadiusM;
  final int reportCount;
  final int distinctUserCount;
  final String priority;
  final String rationale;
  final List<String> limitations;
  final List<String> reportIds;
  final DateTime startedAt;
  final DateTime lastObservedAt;

  factory HotspotDetail.fromJson(Map<String, dynamic> json) {
    final locRaw = json['public_location'];
    final limRaw = json['limitations'];
    final idsRaw = json['report_ids'];
    return HotspotDetail(
      id: (json['id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      primaryCategory: (json['primary_category'] ?? 'other_uncertain')
          .toString(),
      publicLocation: locRaw is Map<String, dynamic>
          ? MapPublicLocation.fromJson(locRaw)
          : const MapPublicLocation(latitude: 0.0, longitude: 0.0),
      extentRadiusM: (json['extent_radius_m'] as num?)?.toInt() ?? 0,
      reportCount: (json['report_count'] as num?)?.toInt() ?? 0,
      distinctUserCount: (json['distinct_user_count'] as num?)?.toInt() ?? 0,
      priority: (json['priority'] ?? 'insufficient_evidence').toString(),
      rationale: (json['rationale'] ?? '').toString(),
      limitations: limRaw is List
          ? limRaw.map((e) => e.toString()).toList()
          : const <String>[],
      reportIds: idsRaw is List
          ? idsRaw.map((e) => e.toString()).toList()
          : const <String>[],
      startedAt:
          DateTime.tryParse((json['started_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      lastObservedAt:
          DateTime.tryParse((json['last_observed_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// In-app proximity alert item (`GET /api/v1/alerts`, `PATCH /api/v1/alerts/{id}/read`).
class AlertItem {
  const AlertItem({
    required this.id,
    required this.clusterId,
    required this.assessmentId,
    required this.title,
    required this.body,
    required this.status,
    required this.createdAt,
    this.readAt,
  });

  final String id;
  final String clusterId;
  final String assessmentId;
  final String title;
  final String body;
  final String status;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isUnread => status == 'unread';

  factory AlertItem.fromJson(Map<String, dynamic> json) {
    final rawReadAt = json['read_at']?.toString();
    return AlertItem(
      id: (json['id'] ?? '').toString(),
      clusterId: (json['cluster_id'] ?? '').toString(),
      assessmentId: (json['assessment_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      body: (json['body'] ?? '').toString(),
      status: (json['status'] ?? 'unread').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      readAt: rawReadAt != null ? DateTime.tryParse(rawReadAt) : null,
    );
  }
}

/// Opt-in proximity alert preferences (`GET`/`PATCH /api/v1/alerts/preferences`).
class AlertPreferences {
  const AlertPreferences({
    required this.userId,
    required this.alertsEnabled,
    this.homeLocationApprox,
    required this.radiusM,
    required this.categories,
    required this.updatedAt,
  });

  final String userId;
  final bool alertsEnabled;
  final MapPublicLocation? homeLocationApprox;
  final int radiusM;
  final List<String> categories;
  final DateTime updatedAt;

  factory AlertPreferences.fromJson(Map<String, dynamic> json) {
    final locRaw = json['home_location_approx'];
    final catsRaw = json['categories'];
    return AlertPreferences(
      userId: (json['user_id'] ?? '').toString(),
      alertsEnabled: json['alerts_enabled'] == true,
      homeLocationApprox: locRaw is Map<String, dynamic>
          ? MapPublicLocation.fromJson(locRaw)
          : null,
      radiusM: (json['radius_m'] as num?)?.toInt() ?? 2000,
      categories: catsRaw is List
          ? catsRaw.map((e) => e.toString()).toList()
          : const <String>[],
      updatedAt:
          DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// HTTP client for FastAPI `/api/v1` endpoints with Bearer auth and 401 refresh.
class ApiClient {
  ApiClient({
    required String baseUrl,
    required this._getAccessToken,
    required this._refreshSession,
    http.Client? httpClient,
    this._timeout = const Duration(seconds: 10),
  }) : _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _httpClient = httpClient ?? http.Client();

  final String _baseUrl;
  final Future<String?> Function() _getAccessToken;
  final Future<String?> Function() _refreshSession;
  final http.Client _httpClient;
  final Duration _timeout;

  /// Fetches the current user's profile; returns `null` on `404 RESOURCE_NOT_FOUND`.
  Future<UserProfile?> getProfile() async {
    try {
      final response = await _sendWithAuth(
        (headers) => _httpClient.get(
          Uri.parse('$_baseUrl/api/v1/profile'),
          headers: headers,
        ),
      );
      return UserProfile.fromJson(_decodeObject(response.body));
    } on ApiException catch (e) {
      if (e.statusCode == 404 && e.code == 'RESOURCE_NOT_FOUND') {
        return null;
      }
      rethrow;
    }
  }

  /// Creates or updates the current user's profile (`PUT /api/v1/profile`).
  Future<UserProfile> upsertProfile({
    required String username,
    String? displayName,
  }) async {
    final trimmedDisplayName = displayName?.trim();
    final payload = <String, dynamic>{
      'username': username.trim(),
      'display_name':
          (trimmedDisplayName == null || trimmedDisplayName.isEmpty)
          ? null
          : trimmedDisplayName,
    };

    final response = await _sendWithAuth(
      (headers) => _httpClient.put(
        Uri.parse('$_baseUrl/api/v1/profile'),
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );
    return UserProfile.fromJson(_decodeObject(response.body));
  }

  /// Uploads an image and runs AI analysis (`POST /api/v1/reports/analyze`).
  Future<AnalyzeReportResponse> analyzeReport({
    required String imagePath,
    required double latitude,
    required double longitude,
    required String locationSource,
    double? locationAccuracyM,
    required DateTime observedAtUtc,
    required String idempotencyKey,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/v1/reports/analyze');
    final response = await sendMultipartWithAuth(() async {
      final request = http.MultipartRequest('POST', uri);
      request.fields['latitude'] = latitude.toString();
      request.fields['longitude'] = longitude.toString();
      request.fields['location_source'] = locationSource;
      if (locationAccuracyM != null) {
        request.fields['location_accuracy_m'] = locationAccuracyM.toString();
      }
      request.fields['observed_at'] = observedAtUtc.toUtc().toIso8601String();
      request.fields['idempotency_key'] = idempotencyKey;
      request.files.add(await http.MultipartFile.fromPath('image', imagePath));
      return request;
    });
    return AnalyzeReportResponse.fromJson(_decodeObject(response.body));
  }

  /// Finalizes a reviewed report (`POST /api/v1/reports`).
  Future<SubmitReportResponse> submitReport({
    required String reportId,
    required String idempotencyKey,
    required String category,
    String? userDescription,
    required double latitude,
    required double longitude,
    required String locationSource,
    required DateTime observedAtUtc,
  }) async {
    final trimmedNotes = userDescription?.trim();
    final payload = <String, dynamic>{
      'report_id': reportId,
      'idempotency_key': idempotencyKey,
      'category': category,
      'user_description': (trimmedNotes == null || trimmedNotes.isEmpty)
          ? null
          : trimmedNotes,
      'latitude': latitude,
      'longitude': longitude,
      'location_source': locationSource,
      'observed_at': observedAtUtc.toUtc().toIso8601String(),
    };

    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        Uri.parse('$_baseUrl/api/v1/reports'),
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );
    return SubmitReportResponse.fromJson(_decodeObject(response.body));
  }

  /// Fetches dynamic hotspot zones and report markers (`GET /api/v1/map/features`).
  Future<MapFeaturesResult> getMapFeatures({
    required double minLat,
    required double minLng,
    required double maxLat,
    required double maxLng,
    List<String>? categories,
    List<String>? priorities,
    int? hours,
    int limit = 100,
  }) async {
    final queryParams = <String, String>{
      'min_lat': minLat.toString(),
      'min_lng': minLng.toString(),
      'max_lat': maxLat.toString(),
      'max_lng': maxLng.toString(),
      'limit': limit.toString(),
    };
    if (categories != null && categories.isNotEmpty) {
      queryParams['categories'] = categories.join(',');
    }
    if (priorities != null && priorities.isNotEmpty) {
      queryParams['priorities'] = priorities.join(',');
    }
    if (hours != null) {
      queryParams['hours'] = hours.toString();
    }

    final uri = Uri.parse(
      '$_baseUrl/api/v1/map/features',
    ).replace(queryParameters: queryParams);
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    return MapFeaturesResult.fromJson(_decodeObject(response.body));
  }

  /// Fetches public-safe hotspot detail (`GET /api/v1/hotspots/{hotspotId}`).
  Future<HotspotDetail> getHotspotDetail(String hotspotId) async {
    final uri = Uri.parse('$_baseUrl/api/v1/hotspots/$hotspotId');
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    return HotspotDetail.fromJson(_decodeObject(response.body));
  }

  /// Lists the current user's in-app alerts (`GET /api/v1/alerts`).
  Future<List<AlertItem>> listAlerts({int limit = 50}) async {
    final uri = Uri.parse(
      '$_baseUrl/api/v1/alerts',
    ).replace(queryParameters: {'limit': limit.toString()});
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    final decoded = _decodeObject(response.body);
    final dataRaw = decoded['data'];
    if (dataRaw is! List) return const <AlertItem>[];
    return dataRaw
        .whereType<Map<String, dynamic>>()
        .map(AlertItem.fromJson)
        .toList();
  }

  /// Marks an in-app alert as read (`PATCH /api/v1/alerts/{alertId}/read`).
  Future<AlertItem> markAlertRead(String alertId) async {
    final uri = Uri.parse('$_baseUrl/api/v1/alerts/$alertId/read');
    final response = await _sendWithAuth(
      (headers) => _httpClient.patch(uri, headers: headers),
    );
    return AlertItem.fromJson(_decodeObject(response.body));
  }

  /// Fetches the current user's alert preferences (`GET /api/v1/alerts/preferences`).
  Future<AlertPreferences> getAlertPreferences() async {
    final uri = Uri.parse('$_baseUrl/api/v1/alerts/preferences');
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    return AlertPreferences.fromJson(_decodeObject(response.body));
  }

  /// Updates the current user's alert preferences (`PATCH /api/v1/alerts/preferences`).
  Future<AlertPreferences> updateAlertPreferences({
    required bool alertsEnabled,
    double? homeLatitude,
    double? homeLongitude,
    required int radiusM,
    required List<String> categories,
  }) async {
    final payload = <String, dynamic>{
      'alerts_enabled': alertsEnabled,
      'home_latitude': homeLatitude,
      'home_longitude': homeLongitude,
      'radius_m': radiusM,
      'categories': categories,
    };
    final uri = Uri.parse('$_baseUrl/api/v1/alerts/preferences');
    final response = await _sendWithAuth(
      (headers) => _httpClient.patch(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );
    return AlertPreferences.fromJson(_decodeObject(response.body));
  }

  /// Sends a multipart request with Bearer auth and builds a fresh request on 401 retry.
  Future<http.Response> sendMultipartWithAuth(
    Future<http.MultipartRequest> Function() buildRequest, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final token = await _getAccessToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(
        statusCode: 401,
        code: 'AUTH_REQUIRED',
        message: 'Authentication required.',
      );
    }

    var response = await _executeMultipart(buildRequest, token, timeout);
    if (response.statusCode == 401) {
      final refreshedToken = await _refreshSession();
      if (refreshedToken != null && refreshedToken.isNotEmpty) {
        response = await _executeMultipart(
          buildRequest,
          refreshedToken,
          timeout,
        );
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    throw _parseError(response);
  }

  Future<http.Response> _executeMultipart(
    Future<http.MultipartRequest> Function() buildRequest,
    String token,
    Duration timeout,
  ) async {
    try {
      final request = await buildRequest();
      request.headers['Accept'] = 'application/json';
      request.headers['Authorization'] = 'Bearer $token';
      final streamed = await _httpClient.send(request).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_TIMEOUT',
        message: 'Request timed out. Please check your connection and retry.',
      );
    } on http.ClientException {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_ERROR',
        message: 'Network request failed. Please try again.',
      );
    } catch (_) {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_UNAVAILABLE',
        message: 'Unable to reach the server. Check your internet connection.',
      );
    }
  }

  Future<http.Response> _sendWithAuth(
    Future<http.Response> Function(Map<String, String> headers) requestFn,
  ) async {
    final token = await _getAccessToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(
        statusCode: 401,
        code: 'AUTH_REQUIRED',
        message: 'Authentication required.',
      );
    }

    var response = await _execute(requestFn, token);
    if (response.statusCode == 401) {
      final refreshedToken = await _refreshSession();
      if (refreshedToken != null && refreshedToken.isNotEmpty) {
        response = await _execute(requestFn, refreshedToken);
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    throw _parseError(response);
  }

  Future<http.Response> _execute(
    Future<http.Response> Function(Map<String, String> headers) requestFn,
    String token,
  ) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };

    try {
      return await requestFn(headers).timeout(_timeout);
    } on TimeoutException {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_TIMEOUT',
        message: 'Request timed out. Please check your connection and retry.',
      );
    } on http.ClientException {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_ERROR',
        message: 'Network request failed. Please try again.',
      );
    } catch (_) {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_UNAVAILABLE',
        message: 'Unable to reach the server. Check your internet connection.',
      );
    }
  }

  Map<String, dynamic> _decodeObject(String body) {
    if (body.trim().isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{};
  }

  ApiException _parseError(http.Response response) {
    final int? retryAfterSeconds = response.statusCode == 429
        ? int.tryParse(response.headers['retry-after']?.trim() ?? '')
        : null;

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map<String, dynamic>) {
          return ApiException(
            statusCode: response.statusCode,
            code: (error['code'] ?? 'HTTP_${response.statusCode}').toString(),
            message:
                (error['message'] ?? 'Request failed (${response.statusCode})')
                    .toString(),
            details: error['details'] is Map<String, dynamic>
                ? error['details'] as Map<String, dynamic>
                : null,
            retryAfterSeconds: retryAfterSeconds,
          );
        }
      }
    } catch (_) {
      // Fall through to generic status-based error when body is non-JSON.
    }

    return ApiException(
      statusCode: response.statusCode,
      code: 'HTTP_${response.statusCode}',
      message: 'Request failed (${response.statusCode}).',
      retryAfterSeconds: retryAfterSeconds,
    );
  }
}
