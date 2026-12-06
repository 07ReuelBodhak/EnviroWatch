import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';

/// Manages NGO-led cleanup projects, applications, and reviewer/NGO actions.
class CleanupsController extends ChangeNotifier {
  CleanupsController({required this.apiClient});

  final ApiClient apiClient;

  bool _isLoading = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  List<CleanupProject> _projects = const <CleanupProject>[];
  final Map<String, CleanupApplication> _applicationsByProject =
      <String, CleanupApplication>{};
  bool _disposed = false;

  bool get isLoading => _isLoading;
  bool get isSubmitting => _isSubmitting;
  String? get errorMessage => _errorMessage;
  List<CleanupProject> get projects => _projects;
  CleanupApplication? applicationFor(String projectId) =>
      _applicationsByProject[projectId];

  Future<void> initialize() => refresh();

  /// Reloads public-safe cleanup projects from `GET /api/v1/cleanups`.
  Future<void> refresh() async {
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final items = await apiClient.listCleanups();
      if (_disposed) return;
      _projects = items;
      _isLoading = false;
      _errorMessage = null;
      _safeNotify();
    } on ApiException catch (e) {
      if (_disposed) return;
      _isLoading = false;
      _errorMessage = e.message;
      _safeNotify();
    } catch (_) {
      if (_disposed) return;
      _isLoading = false;
      _errorMessage = 'Unable to load cleanup opportunities. Please try again.';
      _safeNotify();
    }
  }

  /// Fetches fresh project detail and updates the cached list if present.
  Future<CleanupProject> fetchDetail(String projectId) async {
    final detail = await apiClient.getCleanupDetail(projectId);
    if (!_disposed) {
      _upsertProject(detail);
      _safeNotify();
    }
    return detail;
  }

  /// Submits a citizen application (`paid` or `volunteer_unpaid`).
  Future<CleanupApplication> applyForCleanup({
    required String projectId,
    required String roleName,
    required String participationType,
  }) async {
    _isSubmitting = true;
    _safeNotify();
    try {
      final app = await apiClient.applyForCleanup(
        projectId: projectId,
        roleName: roleName,
        participationType: participationType,
      );
      if (!_disposed) {
        _applicationsByProject[projectId] = app;
      }
      return app;
    } finally {
      if (!_disposed) {
        _isSubmitting = false;
        _safeNotify();
      }
    }
  }

  /// Verifies a report as an NGO/reviewer (`POST /api/v1/reports/{id}/verify`).
  Future<ReportVerification> verifyReport({
    required String reportId,
    required String decision,
    String? inspectionNotes,
    String? ngoId,
  }) async {
    _isSubmitting = true;
    _safeNotify();
    try {
      return await apiClient.verifyReport(
        reportId: reportId,
        decision: decision,
        inspectionNotes: inspectionNotes,
        ngoId: ngoId,
      );
    } finally {
      if (!_disposed) {
        _isSubmitting = false;
        _safeNotify();
      }
    }
  }

  /// Proposes a new cleanup project (`POST /api/v1/cleanups`).
  Future<CleanupProject> createProject({
    required String clusterId,
    required String ngoId,
    required String title,
    required DateTime scheduledStart,
    required DateTime scheduledEnd,
    required String safetyRequirements,
    List<Map<String, dynamic>> participantRoles = const <Map<String, dynamic>>[],
    required double budgetInr,
  }) async {
    _isSubmitting = true;
    _safeNotify();
    try {
      final created = await apiClient.createCleanupProject(
        clusterId: clusterId,
        ngoId: ngoId,
        title: title,
        scheduledStart: scheduledStart,
        scheduledEnd: scheduledEnd,
        safetyRequirements: safetyRequirements,
        participantRoles: participantRoles,
        budgetInr: budgetInr,
      );
      if (!_disposed) {
        _projects = <CleanupProject>[created, ..._projects];
      }
      return created;
    } finally {
      if (!_disposed) {
        _isSubmitting = false;
        _safeNotify();
      }
    }
  }

  /// Approves funding for a cleanup project (`POST /api/v1/cleanups/{id}/approve-funding`).
  Future<CleanupProject> approveFunding(String projectId) async {
    _isSubmitting = true;
    _safeNotify();
    try {
      final updated = await apiClient.approveCleanupFunding(projectId);
      if (!_disposed) {
        _upsertProject(updated);
      }
      return updated;
    } finally {
      if (!_disposed) {
        _isSubmitting = false;
        _safeNotify();
      }
    }
  }

  /// Selects or rejects a cleanup application.
  Future<CleanupApplication> decideApplication({
    required String projectId,
    required String applicationId,
    required String status,
  }) async {
    _isSubmitting = true;
    _safeNotify();
    try {
      return await apiClient.decideCleanupApplication(
        projectId: projectId,
        applicationId: applicationId,
        status: status,
      );
    } finally {
      if (!_disposed) {
        _isSubmitting = false;
        _safeNotify();
      }
    }
  }

  /// Records verified attendance and role-based compensation status.
  Future<CleanupAttendance> recordAttendance({
    required String projectId,
    required String applicationId,
    required double verifiedHours,
    required bool trainingCompleted,
    required bool certificateIssued,
    required String compensationStatus,
    required double payoutAmountInr,
    String? payoutReference,
  }) async {
    _isSubmitting = true;
    _safeNotify();
    try {
      return await apiClient.recordCleanupAttendance(
        projectId: projectId,
        applicationId: applicationId,
        verifiedHours: verifiedHours,
        trainingCompleted: trainingCompleted,
        certificateIssued: certificateIssued,
        compensationStatus: compensationStatus,
        payoutAmountInr: payoutAmountInr,
        payoutReference: payoutReference,
      );
    } finally {
      if (!_disposed) {
        _isSubmitting = false;
        _safeNotify();
      }
    }
  }

  /// Marks a cleanup project complete and triggers reassessment-needed state.
  Future<CleanupCompletion> completeProject({
    required String projectId,
    required String completionNotes,
    required String wasteHandoverSummary,
    String? afterMediaStoragePath,
  }) async {
    _isSubmitting = true;
    _safeNotify();
    try {
      final result = await apiClient.completeCleanupProject(
        projectId: projectId,
        completionNotes: completionNotes,
        wasteHandoverSummary: wasteHandoverSummary,
        afterMediaStoragePath: afterMediaStoragePath,
      );
      if (!_disposed) {
        final idx = _projects.indexWhere((p) => p.id == projectId);
        if (idx != -1) {
          final existing = _projects[idx];
          final next = List<CleanupProject>.from(_projects);
          next[idx] = CleanupProject(
            id: existing.id,
            clusterId: existing.clusterId,
            ngoId: existing.ngoId,
            ngoName: existing.ngoName,
            title: existing.title,
            publicLocation: existing.publicLocation,
            scheduledStart: existing.scheduledStart,
            scheduledEnd: existing.scheduledEnd,
            safetyRequirements: existing.safetyRequirements,
            participantRoles: existing.participantRoles,
            budgetInr: existing.budgetInr,
            fundingStatus: existing.fundingStatus,
            projectStatus: result.projectStatus,
            overlapReviewRequired: existing.overlapReviewRequired,
            remediationStatus: result.remediationStatus,
            userIsOriginalReporter: existing.userIsOriginalReporter,
            createdAt: existing.createdAt,
          );
          _projects = next;
        }
      }
      return result;
    } finally {
      if (!_disposed) {
        _isSubmitting = false;
        _safeNotify();
      }
    }
  }

  void _upsertProject(CleanupProject project) {
    final idx = _projects.indexWhere((p) => p.id == project.id);
    if (idx == -1) {
      _projects = <CleanupProject>[project, ..._projects];
    } else {
      final next = List<CleanupProject>.from(_projects);
      next[idx] = project;
      _projects = next;
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
