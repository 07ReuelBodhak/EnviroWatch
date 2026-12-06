import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import 'local_drafts_repository.dart';
import 'location_service.dart';
import 'report_media_service.dart';

/// Coordinates camera-only capture, durable SQLite drafts, AI analysis, and submission.
class ReportController extends ChangeNotifier {
  ReportController({
    required this._apiClient,
    required this._store,
    required this._mediaService,
    required this._locationService,
    bool? isSupportedPlatform,
  }) : _isSupportedPlatform =
           isSupportedPlatform ?? isAndroidReportingSupported;

  final ApiClient _apiClient;
  final LocalDraftsStore _store;
  final ReportMediaService _mediaService;
  final LocationService _locationService;
  final bool _isSupportedPlatform;

  List<LocalDraft> _drafts = const <LocalDraft>[];
  bool _isBusy = false;
  String? _errorMessage;
  String? _errorCode;
  int? _retryAfterSeconds;
  bool _hasRecoveredDraft = false;

  bool get isSupportedPlatform => _isSupportedPlatform;
  List<LocalDraft> get drafts => List.unmodifiable(_drafts);
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String? get errorCode => _errorCode;
  int? get retryAfterSeconds => _retryAfterSeconds;
  bool get hasRecoveredDraft => _hasRecoveredDraft;

  void clearError() {
    _errorMessage = null;
    _errorCode = null;
    _retryAfterSeconds = null;
    notifyListeners();
  }

  /// Loads persisted drafts and persists any lost photo recovered on Android startup.
  Future<void> initialize({
    String? preRecoveredImagePath,
    String? preRecoveredIdempotencyKey,
    bool checkLostData = false,
  }) async {
    if (!_isSupportedPlatform) {
      _drafts = const <LocalDraft>[];
      notifyListeners();
      return;
    }

    _setBusy(true);
    try {
      String? recoveredPath = preRecoveredImagePath;
      String? recoveredKey = preRecoveredIdempotencyKey;

      if (recoveredPath == null && checkLostData) {
        recoveredKey = generateIdempotencyKey();
        recoveredPath = await _mediaService.recoverLostPhoto(recoveredKey);
      }

      if (recoveredPath != null && recoveredPath.isNotEmpty) {
        final key = recoveredKey ?? generateIdempotencyKey();
        final fix = await _locationService.getCurrentLocation();
        final now = DateTime.now().toUtc().toIso8601String();
        final recoveredDraft = LocalDraft(
          localId: key,
          idempotencyKey: key,
          localImagePath: recoveredPath,
          latitude: fix?.latitude,
          longitude: fix?.longitude,
          locationSource: fix?.source,
          locationAccuracyM: fix?.accuracyM,
          observedAtUtc: now,
          status: fix != null
              ? DraftStatus.draftLocal
              : DraftStatus.needsLocation,
          updatedAtUtc: now,
        );
        await _store.upsertDraft(recoveredDraft);
        _hasRecoveredDraft = true;
      }

      _drafts = await _store.listDrafts();
    } finally {
      _setBusy(false);
    }
  }

  /// Captures a new photo via camera only and saves a local draft (never auto-analyzes).
  Future<LocalDraft?> captureNewDraft() async {
    if (!_isSupportedPlatform) return null;

    _clearErrorsSilently();
    _setBusy(true);
    try {
      final idempotencyKey = generateIdempotencyKey();
      final imagePath = await _mediaService.captureCameraPhoto(idempotencyKey);
      if (imagePath == null) {
        return null;
      }

      final fix = await _locationService.getCurrentLocation();
      final now = DateTime.now().toUtc().toIso8601String();
      final draft = LocalDraft(
        localId: idempotencyKey,
        idempotencyKey: idempotencyKey,
        localImagePath: imagePath,
        latitude: fix?.latitude,
        longitude: fix?.longitude,
        locationSource: fix?.source,
        locationAccuracyM: fix?.accuracyM,
        observedAtUtc: now,
        status: fix != null
            ? DraftStatus.draftLocal
            : DraftStatus.needsLocation,
        lastErrorCode: fix == null ? 'LOCATION_UNAVAILABLE' : null,
        lastErrorMessage: fix == null
            ? 'Location unavailable. Grant foreground location permission and tap Retry Location.'
            : null,
        updatedAtUtc: now,
      );

      await _store.upsertDraft(draft);
      _drafts = await _store.listDrafts();
      return draft;
    } finally {
      _setBusy(false);
    }
  }

  /// Attempts foreground location acquisition for a draft without inventing coordinates.
  Future<LocalDraft?> retryLocation(String localId) async {
    final draft = await _store.getDraft(localId);
    if (draft == null) return null;

    _clearErrorsSilently();
    _setBusy(true);
    try {
      final fix = await _locationService.getCurrentLocation();
      final now = DateTime.now().toUtc().toIso8601String();

      if (fix == null) {
        final updated = draft.copyWith(
          status: draft.status == DraftStatus.awaitingUserReview
              ? DraftStatus.awaitingUserReview
              : DraftStatus.needsLocation,
          lastErrorCode: 'LOCATION_UNAVAILABLE',
          lastErrorMessage:
              'Location unavailable. Enable GPS and grant foreground location permission, then retry.',
          updatedAtUtc: now,
        );
        await _store.upsertDraft(updated);
        _drafts = await _store.listDrafts();
        _errorCode = updated.lastErrorCode;
        _errorMessage = updated.lastErrorMessage;
        return updated;
      }

      final nextStatus = draft.status == DraftStatus.needsLocation
          ? DraftStatus.draftLocal
          : draft.status;
      final updated = draft.copyWith(
        latitude: fix.latitude,
        longitude: fix.longitude,
        locationSource: fix.source,
        locationAccuracyM: fix.accuracyM,
        status: nextStatus,
        clearError: true,
        updatedAtUtc: now,
      );
      await _store.upsertDraft(updated);
      _drafts = await _store.listDrafts();
      return updated;
    } finally {
      _setBusy(false);
    }
  }

  /// Deliberately sends the draft image for AI observation using its stable `idempotency_key`.
  Future<LocalDraft?> analyzeDraft(String localId) async {
    final draft = await _store.getDraft(localId);
    if (draft == null) return null;

    if (!draft.hasLocation) {
      _errorCode = 'LOCATION_UNAVAILABLE';
      _errorMessage = 'Location is required before analyzing this photo.';
      notifyListeners();
      return null;
    }

    if (!_mediaService.localImageExists(draft.localImagePath)) {
      final missing = draft.copyWith(
        status: DraftStatus.analysisFailed,
        lastErrorCode: 'LOCAL_IMAGE_MISSING',
        lastErrorMessage:
            'The local photo file is missing. Please discard this draft and capture a new photo.',
        updatedAtUtc: DateTime.now().toUtc().toIso8601String(),
      );
      await _store.upsertDraft(missing);
      _drafts = await _store.listDrafts();
      _errorCode = missing.lastErrorCode;
      _errorMessage = missing.lastErrorMessage;
      notifyListeners();
      return missing;
    }

    _clearErrorsSilently();
    _setBusy(true);
    try {
      final response = await _apiClient.analyzeReport(
        imagePath: draft.localImagePath,
        latitude: draft.latitude!,
        longitude: draft.longitude!,
        locationSource: draft.locationSource ?? 'gps',
        locationAccuracyM: draft.locationAccuracyM,
        observedAtUtc: DateTime.parse(draft.observedAtUtc).toUtc(),
        idempotencyKey: draft.idempotencyKey,
      );

      final now = DateTime.now().toUtc().toIso8601String();
      if (response.status == 'processing_failed' || response.analysis == null) {
        final failed = draft.copyWith(
          serverReportId: response.reportId,
          status: DraftStatus.analysisFailed,
          lastErrorCode: 'AI_PROCESSING_FAILED',
          lastErrorMessage:
              'AI analysis could not complete. Please retry when ready.',
          updatedAtUtc: now,
        );
        await _store.upsertDraft(failed);
        _drafts = await _store.listDrafts();
        _errorCode = failed.lastErrorCode;
        _errorMessage = failed.lastErrorMessage;
        return failed;
      }

      final ready = draft.copyWith(
        serverReportId: response.reportId,
        analysisJson: jsonEncode(response.analysis!.toJson()),
        category: response.analysis!.primaryCategory ?? 'other_uncertain',
        status: DraftStatus.awaitingUserReview,
        clearError: true,
        updatedAtUtc: now,
      );
      await _store.upsertDraft(ready);
      _drafts = await _store.listDrafts();
      return ready;
    } on ApiException catch (e) {
      final now = DateTime.now().toUtc().toIso8601String();
      final failed = draft.copyWith(
        status: DraftStatus.analysisFailed,
        lastErrorCode: e.code,
        lastErrorMessage: e.message,
        updatedAtUtc: now,
      );
      await _store.upsertDraft(failed);
      _drafts = await _store.listDrafts();
      _errorCode = e.code;
      _errorMessage = e.message;
      _retryAfterSeconds = e.retryAfterSeconds;
      return failed;
    } finally {
      _setBusy(false);
    }
  }

  /// Finalizes an `awaiting_user_review` draft (`POST /api/v1/reports`) without re-calling AI.
  Future<LocalDraft?> submitReviewedDraft({
    required String localId,
    required String category,
    String? userDescription,
    bool requestHumanReview = false,
  }) async {
    final draft = await _store.getDraft(localId);
    if (draft == null ||
        draft.serverReportId == null ||
        draft.serverReportId!.isEmpty ||
        !draft.hasLocation) {
      _errorCode = 'VALIDATION_ERROR';
      _errorMessage = 'Draft is missing analysis or location details.';
      notifyListeners();
      return null;
    }

    _clearErrorsSilently();
    _setBusy(true);
    try {
      final response = await _apiClient.submitReport(
        reportId: draft.serverReportId!,
        idempotencyKey: draft.idempotencyKey,
        category: category,
        userDescription: userDescription,
        latitude: draft.latitude!,
        longitude: draft.longitude!,
        locationSource: draft.locationSource ?? 'gps',
        observedAtUtc: DateTime.parse(draft.observedAtUtc).toUtc(),
        requestHumanReview: requestHumanReview,
      );

      final nextStatus = switch (response.status) {
        DraftStatus.notReportable => DraftStatus.notReportable,
        DraftStatus.pendingHumanReview => DraftStatus.pendingHumanReview,
        _ => DraftStatus.submitted,
      };
      final now = DateTime.now().toUtc().toIso8601String();
      final submitted = draft.copyWith(
        category: category,
        userDescription: userDescription,
        status: nextStatus,
        clearError: true,
        updatedAtUtc: now,
      );
      await _store.upsertDraft(submitted);
      await _mediaService.deleteLocalImage(draft.localImagePath);
      _drafts = await _store.listDrafts();
      return submitted;
    } on ApiException catch (e) {
      final now = DateTime.now().toUtc().toIso8601String();
      final updated = draft.copyWith(
        category: category,
        userDescription: userDescription,
        lastErrorCode: e.code,
        lastErrorMessage: e.message,
        updatedAtUtc: now,
      );
      await _store.upsertDraft(updated);
      _drafts = await _store.listDrafts();
      _errorCode = e.code;
      _errorMessage = e.message;
      _retryAfterSeconds = e.retryAfterSeconds;
      return null;
    } finally {
      _setBusy(false);
    }
  }

  /// Permanently discards a local draft and deletes its persistent image file.
  Future<void> discardDraft(String localId) async {
    final draft = await _store.getDraft(localId);
    if (draft == null) return;

    _clearErrorsSilently();
    _setBusy(true);
    try {
      await _mediaService.deleteLocalImage(draft.localImagePath);
      await _store.deleteDraft(localId);
      _drafts = await _store.listDrafts();
    } finally {
      _setBusy(false);
    }
  }

  void _clearErrorsSilently() {
    _errorMessage = null;
    _errorCode = null;
    _retryAfterSeconds = null;
  }

  void _setBusy(bool value) {
    _isBusy = value;
    notifyListeners();
  }
}
