import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Structured API exception matching the backend `{ "error": { ... } }` envelope.
class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.details,
  });

  final int statusCode;
  final String code;
  final String message;
  final Map<String, dynamic>? details;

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
    } on SocketException {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_UNAVAILABLE',
        message: 'Unable to reach the server. Check your internet connection.',
      );
    } on http.ClientException {
      throw const ApiException(
        statusCode: 0,
        code: 'NETWORK_ERROR',
        message: 'Network request failed. Please try again.',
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
    );
  }
}
