import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../core/network/api_client.dart';

/// Client-side SQLite state machine values for `local_drafts`.
abstract final class DraftStatus {
  static const String needsLocation = 'needs_location';
  static const String draftLocal = 'draft_local';
  static const String analysisFailed = 'analysis_failed';
  static const String awaitingUserReview = 'awaiting_user_review';
  static const String notReportable = 'not_reportable';
  static const String pendingHumanReview = 'pending_human_review';
  static const String submitted = 'submitted';
}

/// Generates a UUID v4 string without requiring an external package.
String generateIdempotencyKey([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-'
      '${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-'
      '${hex.substring(20, 32)}';
}

/// Durable local draft record stored in SQLite `local_drafts`.
class LocalDraft {
  const LocalDraft({
    required this.localId,
    required this.idempotencyKey,
    required this.localImagePath,
    this.serverReportId,
    this.analysisJson,
    this.category,
    this.userDescription,
    this.latitude,
    this.longitude,
    this.locationSource,
    this.locationAccuracyM,
    required this.observedAtUtc,
    required this.status,
    this.lastErrorCode,
    this.lastErrorMessage,
    required this.updatedAtUtc,
  });

  final String localId;
  final String idempotencyKey;
  final String localImagePath;
  final String? serverReportId;
  final String? analysisJson;
  final String? category;
  final String? userDescription;
  final double? latitude;
  final double? longitude;
  final String? locationSource;
  final double? locationAccuracyM;
  final String observedAtUtc;
  final String status;
  final String? lastErrorCode;
  final String? lastErrorMessage;
  final String updatedAtUtc;

  bool get hasLocation =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite;

  ReportAnalysis? get parsedAnalysis {
    final raw = analysisJson;
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return ReportAnalysis.fromJson(decoded);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  LocalDraft copyWith({
    String? serverReportId,
    bool clearServerReportId = false,
    String? analysisJson,
    bool clearAnalysisJson = false,
    String? category,
    String? userDescription,
    double? latitude,
    double? longitude,
    String? locationSource,
    double? locationAccuracyM,
    String? status,
    String? lastErrorCode,
    bool clearError = false,
    String? lastErrorMessage,
    String? updatedAtUtc,
  }) {
    return LocalDraft(
      localId: localId,
      idempotencyKey: idempotencyKey,
      localImagePath: localImagePath,
      serverReportId: clearServerReportId
          ? null
          : (serverReportId ?? this.serverReportId),
      analysisJson: clearAnalysisJson
          ? null
          : (analysisJson ?? this.analysisJson),
      category: category ?? this.category,
      userDescription: userDescription ?? this.userDescription,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      locationSource: locationSource ?? this.locationSource,
      locationAccuracyM: locationAccuracyM ?? this.locationAccuracyM,
      observedAtUtc: observedAtUtc,
      status: status ?? this.status,
      lastErrorCode: clearError ? null : (lastErrorCode ?? this.lastErrorCode),
      lastErrorMessage: clearError
          ? null
          : (lastErrorMessage ?? this.lastErrorMessage),
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
    'local_id': localId,
    'idempotency_key': idempotencyKey,
    'local_image_path': localImagePath,
    'server_report_id': serverReportId,
    'analysis_json': analysisJson,
    'category': category,
    'user_description': userDescription,
    'latitude': latitude,
    'longitude': longitude,
    'location_source': locationSource,
    'location_accuracy_m': locationAccuracyM,
    'observed_at_utc': observedAtUtc,
    'status': status,
    'last_error_code': lastErrorCode,
    'last_error_message': lastErrorMessage,
    'updated_at_utc': updatedAtUtc,
  };

  factory LocalDraft.fromMap(Map<String, Object?> map) {
    return LocalDraft(
      localId: (map['local_id'] ?? '').toString(),
      idempotencyKey: (map['idempotency_key'] ?? '').toString(),
      localImagePath: (map['local_image_path'] ?? '').toString(),
      serverReportId: map['server_report_id'] as String?,
      analysisJson: map['analysis_json'] as String?,
      category: map['category'] as String?,
      userDescription: map['user_description'] as String?,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      locationSource: map['location_source'] as String?,
      locationAccuracyM: (map['location_accuracy_m'] as num?)?.toDouble(),
      observedAtUtc: (map['observed_at_utc'] ?? '').toString(),
      status: (map['status'] ?? DraftStatus.draftLocal).toString(),
      lastErrorCode: map['last_error_code'] as String?,
      lastErrorMessage: map['last_error_message'] as String?,
      updatedAtUtc: (map['updated_at_utc'] ?? '').toString(),
    );
  }
}

/// Persistence interface for `local_drafts` (SQLite in production, in-memory in tests).
abstract class LocalDraftsStore {
  Future<List<LocalDraft>> listDrafts();
  Future<LocalDraft?> getDraft(String localId);
  Future<void> upsertDraft(LocalDraft draft);
  Future<void> deleteDraft(String localId);
}

/// SQLite-backed [LocalDraftsStore] for Android.
class SqfliteLocalDraftsStore implements LocalDraftsStore {
  static const String tableName = 'local_drafts';
  Database? _db;

  Future<Database> _database() async {
    final existing = _db;
    if (existing != null && existing.isOpen) return existing;

    final dbDir = await getDatabasesPath();
    final path = '$dbDir/envirowatch_drafts.db';
    final opened = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $tableName (
            local_id TEXT PRIMARY KEY,
            idempotency_key TEXT UNIQUE NOT NULL,
            local_image_path TEXT NOT NULL,
            server_report_id TEXT,
            analysis_json TEXT,
            category TEXT,
            user_description TEXT,
            latitude REAL,
            longitude REAL,
            location_source TEXT,
            location_accuracy_m REAL,
            observed_at_utc TEXT NOT NULL,
            status TEXT NOT NULL,
            last_error_code TEXT,
            last_error_message TEXT,
            updated_at_utc TEXT NOT NULL
          )
        ''');
      },
    );
    _db = opened;
    return opened;
  }

  @override
  Future<List<LocalDraft>> listDrafts() async {
    final db = await _database();
    final rows = await db.query(tableName, orderBy: 'updated_at_utc DESC');
    return rows.map(LocalDraft.fromMap).toList();
  }

  @override
  Future<LocalDraft?> getDraft(String localId) async {
    final db = await _database();
    final rows = await db.query(
      tableName,
      where: 'local_id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LocalDraft.fromMap(rows.first);
  }

  @override
  Future<void> upsertDraft(LocalDraft draft) async {
    final db = await _database();
    await db.insert(
      tableName,
      draft.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteDraft(String localId) async {
    final db = await _database();
    await db.delete(tableName, where: 'local_id = ?', whereArgs: [localId]);
  }
}
