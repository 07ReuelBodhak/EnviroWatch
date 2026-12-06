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
  bool get isAccountRestricted => code == 'ACCOUNT_RESTRICTED';
  String? get restrictionId => details?['restriction_id']?.toString();
  String? get restrictionReason => details?['reason']?.toString();
  DateTime? get restrictedUntil {
    final raw = details?['restricted_until']?.toString();
    return raw == null ? null : DateTime.tryParse(raw);
  }

  String? get blockedAction => details?['blocked_action']?.toString();
  String? get appealStatus => details?['appeal_status']?.toString();

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

/// Authenticated user profile returned by `/api/v1/profile`.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.isDeleted = false,
    this.createdAt,
  });

  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final bool isDeleted;
  final DateTime? createdAt;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['user_id'] ?? json['id'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      displayName: json['display_name'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      isDeleted: json['is_deleted'] == true,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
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
    this.visibleMaterial = '',
    this.approximateScale = 'unclear',
    this.improperDisposalIndicators = const <String>[],
    this.exposurePathways = const <String>[],
    this.hazardousIndicators = const <String>[],
  });

  final String category;
  final String description;
  final List<String> visualEvidence;
  final String uncertainty;
  final String visibleMaterial;
  final String approximateScale;
  final List<String> improperDisposalIndicators;
  final List<String> exposurePathways;
  final List<String> hazardousIndicators;

  factory ReportObservation.fromJson(Map<String, dynamic> json) {
    return ReportObservation(
      category: (json['category'] ?? 'other_uncertain').toString(),
      description: (json['description'] ?? '').toString(),
      visualEvidence: _stringList(json['visual_evidence']),
      uncertainty: (json['uncertainty'] ?? '').toString(),
      visibleMaterial: (json['visible_material'] ?? '').toString(),
      approximateScale: (json['approximate_scale'] ?? 'unclear').toString(),
      improperDisposalIndicators: _stringList(
        json['improper_disposal_indicators'],
      ),
      exposurePathways: _stringList(json['exposure_pathways']),
      hazardousIndicators: _stringList(json['hazardous_indicators']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'category': category,
    'description': description,
    'visual_evidence': visualEvidence,
    'uncertainty': uncertainty,
    'visible_material': visibleMaterial,
    'approximate_scale': approximateScale,
    'improper_disposal_indicators': improperDisposalIndicators,
    'exposure_pathways': exposurePathways,
    'hazardous_indicators': hazardousIndicators,
  };
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const <String>[];
  return raw.map((e) => e.toString()).toList();
}

/// Non-diagnostic AI analysis payload returned by `POST /api/v1/reports/analyze`.
class ReportAnalysis {
  const ReportAnalysis({
    required this.schemaVersion,
    required this.classificationStatus,
    required this.observations,
    required this.limitations,
    this.reportability = 'reportable',
    this.hazardCertainty = 'standard_observable',
    this.aiConfidence = 'medium',
    this.environmentalSeverity = 'unknown',
    this.wasteRegulatoryHint = 'other_uncertain',
    this.requiresHumanReview = false,
    this.screeningExplanation = '',
  });

  final String schemaVersion;
  final String classificationStatus;
  final List<ReportObservation> observations;
  final List<String> limitations;
  final String reportability;
  final String hazardCertainty;
  final String aiConfidence;
  final String environmentalSeverity;
  final String wasteRegulatoryHint;
  final bool requiresHumanReview;
  final String screeningExplanation;

  String? get primaryCategory =>
      observations.isNotEmpty ? observations.first.category : null;

  String? get primaryDescription =>
      observations.isNotEmpty ? observations.first.description : null;

  factory ReportAnalysis.fromJson(Map<String, dynamic> json) {
    final obsRaw = json['observations'];
    final classificationStatus =
        (json['classification_status'] ?? 'uncertain').toString();
    final defaultConfidence = classificationStatus == 'classified'
        ? 'high'
        : 'low';
    return ReportAnalysis(
      schemaVersion: (json['schema_version'] ?? '1').toString(),
      classificationStatus: classificationStatus,
      observations: obsRaw is List
          ? obsRaw
                .whereType<Map<String, dynamic>>()
                .map(ReportObservation.fromJson)
                .toList()
          : const <ReportObservation>[],
      limitations: _stringList(json['limitations']),
      reportability: (json['reportability'] ?? 'reportable').toString(),
      hazardCertainty:
          (json['hazard_certainty'] ?? 'standard_observable').toString(),
      aiConfidence:
          (json['ai_confidence'] ?? defaultConfidence).toString(),
      environmentalSeverity:
          (json['environmental_severity'] ?? 'unknown').toString(),
      wasteRegulatoryHint:
          (json['waste_regulatory_hint'] ?? 'other_uncertain').toString(),
      requiresHumanReview: json['requires_human_review'] == true,
      screeningExplanation:
          (json['screening_explanation'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schema_version': schemaVersion,
    'classification_status': classificationStatus,
    'reportability': reportability,
    'hazard_certainty': hazardCertainty,
    'ai_confidence': aiConfidence,
    'environmental_severity': environmentalSeverity,
    'waste_regulatory_hint': wasteRegulatoryHint,
    'requires_human_review': requiresHumanReview,
    'screening_explanation': screeningExplanation,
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

/// Public-safe individual report detail (`GET /api/v1/reports/{reportId}`).
class PublicReportDetail {
  const PublicReportDetail({
    required this.id,
    required this.category,
    required this.status,
    required this.publicLocation,
    required this.observedAt,
    required this.createdAt,
    this.userDescription,
    this.signedImageUrl,
    this.analysis,
    this.reportability,
    this.hazardCertainty,
    this.aiConfidence,
    this.environmentalSeverity,
    this.requiresHumanReview = false,
    this.authorDisplayLabel = 'Community member',
    this.clusterId,
  });

  final String id;
  final String category;
  final String? userDescription;
  final String status;
  final MapPublicLocation publicLocation;
  final DateTime observedAt;
  final DateTime createdAt;
  final String? signedImageUrl;
  final ReportAnalysis? analysis;
  final String? reportability;
  final String? hazardCertainty;
  final String? aiConfidence;
  final String? environmentalSeverity;
  final bool requiresHumanReview;
  final String authorDisplayLabel;
  final String? clusterId;

  factory PublicReportDetail.fromJson(Map<String, dynamic> json) {
    final locRaw = json['public_location'];
    final analysisRaw = json['analysis'];
    final authorRaw = (json['author_display_label'] ?? '').toString().trim();
    return PublicReportDetail(
      id: (json['id'] ?? '').toString(),
      category: (json['category'] ?? 'other_uncertain').toString(),
      userDescription: json['user_description'] as String?,
      status: (json['status'] ?? '').toString(),
      publicLocation: locRaw is Map<String, dynamic>
          ? MapPublicLocation.fromJson(locRaw)
          : const MapPublicLocation(latitude: 0.0, longitude: 0.0),
      observedAt:
          DateTime.tryParse((json['observed_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      signedImageUrl: json['signed_image_url'] as String?,
      analysis: analysisRaw is Map<String, dynamic>
          ? ReportAnalysis.fromJson(analysisRaw)
          : null,
      reportability: json['reportability'] as String?,
      hazardCertainty: json['hazard_certainty'] as String?,
      aiConfidence: json['ai_confidence'] as String?,
      environmentalSeverity: json['environmental_severity'] as String?,
      requiresHumanReview: json['requires_human_review'] == true,
      authorDisplayLabel: authorRaw.isEmpty ? 'Community member' : authorRaw,
      clusterId: json['cluster_id'] as String?,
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
    this.remediationStatus = 'open',
    this.requiresReassessment = false,
    this.activeCleanupProjectId,
  });

  final String id;
  final MapPublicLocation publicLocation;
  final int extentRadiusM;
  final String priority;
  final int reportCount;
  final List<String> categories;
  final DateTime lastUpdatedAt;
  final String remediationStatus;
  final bool requiresReassessment;
  final String? activeCleanupProjectId;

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
      remediationStatus: (json['remediation_status'] ?? 'open').toString(),
      requiresReassessment: json['requires_reassessment'] == true,
      activeCleanupProjectId: json['active_cleanup_project_id']?.toString(),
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
    this.remediationStatus = 'open',
    this.requiresReassessment = false,
    this.activeCleanupProjectId,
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
  final String remediationStatus;
  final bool requiresReassessment;
  final String? activeCleanupProjectId;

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
      remediationStatus: (json['remediation_status'] ?? 'open').toString(),
      requiresReassessment: json['requires_reassessment'] == true,
      activeCleanupProjectId: json['active_cleanup_project_id']?.toString(),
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

/// NGO/reviewer verification response (`POST /api/v1/reports/{reportId}/verify`).
class ReportVerification {
  const ReportVerification({
    required this.reportId,
    required this.status,
    required this.decision,
    this.clusterId,
  });

  final String reportId;
  final String status;
  final String decision;
  final String? clusterId;

  factory ReportVerification.fromJson(Map<String, dynamic> json) {
    return ReportVerification(
      reportId: (json['report_id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      decision: (json['decision'] ?? '').toString(),
      clusterId: json['cluster_id']?.toString(),
    );
  }
}

/// Public-safe NGO cleanup project (`GET /api/v1/cleanups`, `GET /api/v1/cleanups/{id}`).
class CleanupProject {
  const CleanupProject({
    required this.id,
    required this.clusterId,
    required this.ngoId,
    required this.ngoName,
    required this.title,
    required this.publicLocation,
    required this.scheduledStart,
    required this.scheduledEnd,
    required this.safetyRequirements,
    required this.participantRoles,
    required this.budgetInr,
    required this.fundingStatus,
    required this.projectStatus,
    required this.overlapReviewRequired,
    required this.remediationStatus,
    this.userIsOriginalReporter = false,
    required this.createdAt,
  });

  final String id;
  final String clusterId;
  final String ngoId;
  final String ngoName;
  final String title;
  final MapPublicLocation publicLocation;
  final DateTime scheduledStart;
  final DateTime scheduledEnd;
  final String safetyRequirements;
  final List<Map<String, dynamic>> participantRoles;
  final double budgetInr;
  final String fundingStatus;
  final String projectStatus;
  final bool overlapReviewRequired;
  final String remediationStatus;
  final bool userIsOriginalReporter;
  final DateTime createdAt;

  factory CleanupProject.fromJson(Map<String, dynamic> json) {
    final locRaw = json['public_location'];
    final rolesRaw = json['participant_roles'];
    return CleanupProject(
      id: (json['id'] ?? '').toString(),
      clusterId: (json['cluster_id'] ?? '').toString(),
      ngoId: (json['ngo_id'] ?? '').toString(),
      ngoName: (json['ngo_name'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      publicLocation: locRaw is Map<String, dynamic>
          ? MapPublicLocation.fromJson(locRaw)
          : const MapPublicLocation(latitude: 0.0, longitude: 0.0),
      scheduledStart:
          DateTime.tryParse((json['scheduled_start'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      scheduledEnd:
          DateTime.tryParse((json['scheduled_end'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      safetyRequirements: (json['safety_requirements'] ?? '').toString(),
      participantRoles: rolesRaw is List
          ? rolesRaw.whereType<Map<String, dynamic>>().toList()
          : const <Map<String, dynamic>>[],
      budgetInr: (json['budget_inr'] as num?)?.toDouble() ?? 0.0,
      fundingStatus: (json['funding_status'] ?? 'pending_review').toString(),
      projectStatus: (json['project_status'] ?? 'proposed').toString(),
      overlapReviewRequired: json['overlap_review_required'] == true,
      remediationStatus: (json['remediation_status'] ?? 'open').toString(),
      userIsOriginalReporter: json['user_is_original_reporter'] == true,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Cleanup application response (`POST /api/v1/cleanups/{id}/apply`, `PATCH .../applications/{appId}`).
class CleanupApplication {
  const CleanupApplication({
    required this.id,
    required this.projectId,
    required this.userId,
    required this.roleName,
    required this.participationType,
    required this.status,
    required this.isOriginalReporter,
    required this.createdAt,
  });

  final String id;
  final String projectId;
  final String userId;
  final String roleName;
  final String participationType;
  final String status;
  final bool isOriginalReporter;
  final DateTime createdAt;

  factory CleanupApplication.fromJson(Map<String, dynamic> json) {
    return CleanupApplication(
      id: (json['id'] ?? '').toString(),
      projectId: (json['project_id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      roleName: (json['role_name'] ?? '').toString(),
      participationType: (json['participation_type'] ?? 'volunteer_unpaid')
          .toString(),
      status: (json['status'] ?? 'applied').toString(),
      isOriginalReporter: json['is_original_reporter'] == true,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Cleanup attendance and payout status (`POST /api/v1/cleanups/{id}/attendance`).
class CleanupAttendance {
  const CleanupAttendance({
    required this.id,
    required this.applicationId,
    required this.projectId,
    required this.userId,
    required this.verifiedHours,
    required this.trainingCompleted,
    required this.certificateIssued,
    this.verifiedBySupervisorId,
    required this.compensationStatus,
    required this.payoutAmountInr,
    this.payoutReference,
    required this.createdAt,
  });

  final String id;
  final String applicationId;
  final String projectId;
  final String userId;
  final double verifiedHours;
  final bool trainingCompleted;
  final bool certificateIssued;
  final String? verifiedBySupervisorId;
  final String compensationStatus;
  final double payoutAmountInr;
  final String? payoutReference;
  final DateTime createdAt;

  factory CleanupAttendance.fromJson(Map<String, dynamic> json) {
    return CleanupAttendance(
      id: (json['id'] ?? '').toString(),
      applicationId: (json['application_id'] ?? '').toString(),
      projectId: (json['project_id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      verifiedHours: (json['verified_hours'] as num?)?.toDouble() ?? 0.0,
      trainingCompleted: json['training_completed'] == true,
      certificateIssued: json['certificate_issued'] == true,
      verifiedBySupervisorId: json['verified_by_supervisor_id']?.toString(),
      compensationStatus: (json['compensation_status'] ?? 'not_applicable')
          .toString(),
      payoutAmountInr: (json['payout_amount_inr'] as num?)?.toDouble() ?? 0.0,
      payoutReference: json['payout_reference']?.toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Cleanup completion response (`POST /api/v1/cleanups/{id}/complete`).
class CleanupCompletion {
  const CleanupCompletion({
    required this.projectId,
    required this.clusterId,
    required this.projectStatus,
    required this.remediationStatus,
    required this.requiresReassessment,
  });

  final String projectId;
  final String clusterId;
  final String projectStatus;
  final String remediationStatus;
  final bool requiresReassessment;

  factory CleanupCompletion.fromJson(Map<String, dynamic> json) {
    return CleanupCompletion(
      projectId: (json['project_id'] ?? '').toString(),
      clusterId: (json['cluster_id'] ?? '').toString(),
      projectStatus: (json['project_status'] ?? '').toString(),
      remediationStatus: (json['remediation_status'] ?? '').toString(),
      requiresReassessment: json['requires_reassessment'] == true,
    );
  }
}

/// Earned/progress badge item returned inside `ProfileDashboard`.
class BadgeItem {
  const BadgeItem({
    required this.code,
    required this.category,
    required this.title,
    required this.description,
    required this.milestoneCount,
    required this.progress,
    required this.earned,
    this.earnedAt,
  });

  final String code;
  final String category;
  final String title;
  final String description;
  final int milestoneCount;
  final int progress;
  final bool earned;
  final DateTime? earnedAt;

  factory BadgeItem.fromJson(Map<String, dynamic> json) {
    return BadgeItem(
      code: (json['code'] ?? '').toString(),
      category: (json['category'] ?? 'reporting').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      milestoneCount: (json['milestone_count'] as num?)?.toInt() ?? 1,
      progress: (json['progress'] as num?)?.toInt() ?? 0,
      earned: json['earned'] == true,
      earnedAt: json['earned_at'] != null
          ? DateTime.tryParse(json['earned_at'].toString())
          : null,
    );
  }
}

/// Aggregated user participation statistics (`ProfileDashboard.stats`).
class ProfileStats {
  const ProfileStats({
    required this.verifiedReportsCount,
    required this.completedCleanupsCount,
    required this.totalVerifiedHours,
    required this.earnedBadgesCount,
  });

  final int verifiedReportsCount;
  final int completedCleanupsCount;
  final double totalVerifiedHours;
  final int earnedBadgesCount;

  factory ProfileStats.fromJson(Map<String, dynamic> json) {
    return ProfileStats(
      verifiedReportsCount:
          (json['verified_reports_count'] as num?)?.toInt() ?? 0,
      completedCleanupsCount:
          (json['completed_cleanups_count'] as num?)?.toInt() ?? 0,
      totalVerifiedHours:
          (json['total_verified_hours'] as num?)?.toDouble() ?? 0.0,
      earnedBadgesCount: (json['earned_badges_count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Owner's report summary without exact coordinates or private storage keys.
class MyReportItem {
  const MyReportItem({
    required this.id,
    this.category,
    required this.status,
    this.reportability,
    required this.publicLocation,
    required this.observedAt,
    required this.createdAt,
    this.clusterId,
  });

  final String id;
  final String? category;
  final String status;
  final String? reportability;
  final MapPublicLocation publicLocation;
  final DateTime observedAt;
  final DateTime createdAt;
  final String? clusterId;

  factory MyReportItem.fromJson(Map<String, dynamic> json) {
    final locRaw = json['public_location'];
    return MyReportItem(
      id: (json['id'] ?? '').toString(),
      category: json['category']?.toString(),
      status: (json['status'] ?? 'submitted').toString(),
      reportability: json['reportability']?.toString(),
      publicLocation: locRaw is Map<String, dynamic>
          ? MapPublicLocation.fromJson(locRaw)
          : const MapPublicLocation(latitude: 0.0, longitude: 0.0),
      observedAt:
          DateTime.tryParse((json['observed_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      clusterId: json['cluster_id']?.toString(),
    );
  }
}

/// User's cleanup participation and attendance history item.
class NgoActivityItem {
  const NgoActivityItem({
    required this.projectId,
    required this.projectTitle,
    required this.ngoName,
    required this.projectStatus,
    required this.applicationStatus,
    required this.participationType,
    required this.roleName,
    this.verifiedHours = 0.0,
    this.trainingCompleted = false,
    this.trainingCode,
    this.certificateIssued = false,
    this.compensationStatus,
    this.payoutAmountInr = 0.0,
    required this.scheduledStart,
    required this.scheduledEnd,
  });

  final String projectId;
  final String projectTitle;
  final String ngoName;
  final String projectStatus;
  final String applicationStatus;
  final String participationType;
  final String roleName;
  final double verifiedHours;
  final bool trainingCompleted;
  final String? trainingCode;
  final bool certificateIssued;
  final String? compensationStatus;
  final double payoutAmountInr;
  final DateTime scheduledStart;
  final DateTime scheduledEnd;

  factory NgoActivityItem.fromJson(Map<String, dynamic> json) {
    return NgoActivityItem(
      projectId: (json['project_id'] ?? '').toString(),
      projectTitle: (json['project_title'] ?? '').toString(),
      ngoName: (json['ngo_name'] ?? '').toString(),
      projectStatus: (json['project_status'] ?? '').toString(),
      applicationStatus: (json['application_status'] ?? 'applied').toString(),
      participationType: (json['participation_type'] ?? 'volunteer_unpaid')
          .toString(),
      roleName: (json['role_name'] ?? '').toString(),
      verifiedHours: (json['verified_hours'] as num?)?.toDouble() ?? 0.0,
      trainingCompleted: json['training_completed'] == true,
      trainingCode: json['training_code']?.toString(),
      certificateIssued: json['certificate_issued'] == true,
      compensationStatus: json['compensation_status']?.toString(),
      payoutAmountInr: (json['payout_amount_inr'] as num?)?.toDouble() ?? 0.0,
      scheduledStart:
          DateTime.tryParse((json['scheduled_start'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      scheduledEnd:
          DateTime.tryParse((json['scheduled_end'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Certificate and training summary derived from verified NGO cleanup participation.
class CertificateItem {
  const CertificateItem({
    required this.projectId,
    required this.projectTitle,
    required this.ngoName,
    required this.roleName,
    this.trainingCode,
    required this.verifiedHours,
    required this.trainingCompleted,
    required this.certificateIssued,
    required this.completedAt,
  });

  final String projectId;
  final String projectTitle;
  final String ngoName;
  final String roleName;
  final String? trainingCode;
  final double verifiedHours;
  final bool trainingCompleted;
  final bool certificateIssued;
  final DateTime completedAt;

  factory CertificateItem.fromNgoActivity(NgoActivityItem item) {
    return CertificateItem(
      projectId: item.projectId,
      projectTitle: item.projectTitle,
      ngoName: item.ngoName,
      roleName: item.roleName,
      trainingCode: item.trainingCode,
      verifiedHours: item.verifiedHours,
      trainingCompleted: item.trainingCompleted,
      certificateIssued: item.certificateIssued,
      completedAt: item.scheduledEnd,
    );
  }
}

/// Active account restriction details shown on dashboard.
class ActiveRestriction {
  const ActiveRestriction({
    required this.id,
    required this.violationNumber,
    required this.reason,
    required this.restrictedFrom,
    required this.restrictedUntil,
    required this.manualReviewRequired,
    required this.status,
    this.appealStatus,
  });

  final String id;
  final int violationNumber;
  final String reason;
  final DateTime restrictedFrom;
  final DateTime restrictedUntil;
  final bool manualReviewRequired;
  final String status;
  final String? appealStatus;

  bool get isCurrentlyActive =>
      status == 'active' && restrictedUntil.isAfter(DateTime.now().toUtc());

  factory ActiveRestriction.fromJson(Map<String, dynamic> json) {
    return ActiveRestriction(
      id: (json['id'] ?? '').toString(),
      violationNumber: (json['violation_number'] as num?)?.toInt() ?? 1,
      reason: (json['reason'] ?? '').toString(),
      restrictedFrom:
          DateTime.tryParse((json['restricted_from'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      restrictedUntil:
          DateTime.tryParse((json['restricted_until'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      manualReviewRequired: json['manual_review_required'] == true,
      status: (json['status'] ?? 'active').toString(),
      appealStatus: json['appeal_status']?.toString(),
    );
  }
}

/// Full user dashboard response (`GET /api/v1/profile/dashboard`).
class ProfileDashboard {
  const ProfileDashboard({
    required this.profile,
    required this.stats,
    required this.badges,
    required this.myReports,
    required this.ngoHistory,
    this.activeRestriction,
  });

  final UserProfile profile;
  final ProfileStats stats;
  final List<BadgeItem> badges;
  final List<MyReportItem> myReports;
  final List<NgoActivityItem> ngoHistory;
  final ActiveRestriction? activeRestriction;

  List<CertificateItem> get certificates => ngoHistory
      .where(
        (item) =>
            item.certificateIssued ||
            item.trainingCompleted ||
            item.applicationStatus == 'completed',
      )
      .map(CertificateItem.fromNgoActivity)
      .toList();

  factory ProfileDashboard.fromJson(Map<String, dynamic> json) {
    final badgesRaw = json['badges'];
    final reportsRaw = json['my_reports'];
    final ngoRaw = json['ngo_history'];
    final restrictionRaw = json['active_restriction'];

    return ProfileDashboard(
      profile: UserProfile.fromJson(
        json['profile'] is Map<String, dynamic>
            ? json['profile'] as Map<String, dynamic>
            : const <String, dynamic>{},
      ),
      stats: ProfileStats.fromJson(
        json['stats'] is Map<String, dynamic>
            ? json['stats'] as Map<String, dynamic>
            : const <String, dynamic>{},
      ),
      badges: badgesRaw is List
          ? badgesRaw
                .whereType<Map<String, dynamic>>()
                .map(BadgeItem.fromJson)
                .toList()
          : const <BadgeItem>[],
      myReports: reportsRaw is List
          ? reportsRaw
                .whereType<Map<String, dynamic>>()
                .map(MyReportItem.fromJson)
                .toList()
          : const <MyReportItem>[],
      ngoHistory: ngoRaw is List
          ? ngoRaw
                .whereType<Map<String, dynamic>>()
                .map(NgoActivityItem.fromJson)
                .toList()
          : const <NgoActivityItem>[],
      activeRestriction: restrictionRaw is Map<String, dynamic>
          ? ActiveRestriction.fromJson(restrictionRaw)
          : null,
    );
  }
}

/// Response from `POST /api/v1/profile/avatar`.
class AvatarUploadResult {
  const AvatarUploadResult({required this.avatarStoragePath, this.avatarUrl});

  final String avatarStoragePath;
  final String? avatarUrl;

  factory AvatarUploadResult.fromJson(Map<String, dynamic> json) {
    return AvatarUploadResult(
      avatarStoragePath: (json['avatar_storage_path'] ?? '').toString(),
      avatarUrl: json['avatar_url'] as String?,
    );
  }
}

/// Response from `POST /api/v1/restrictions/{restrictionId}/appeal`.
class RestrictionAppealResult {
  const RestrictionAppealResult({
    required this.id,
    required this.restrictionId,
    required this.appealReason,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String restrictionId;
  final String appealReason;
  final String status;
  final DateTime createdAt;

  factory RestrictionAppealResult.fromJson(Map<String, dynamic> json) {
    return RestrictionAppealResult(
      id: (json['id'] ?? '').toString(),
      restrictionId: (json['restriction_id'] ?? '').toString(),
      appealReason: (json['appeal_reason'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Response from `POST /api/v1/profile/delete`.
class AccountDeleteResult {
  const AccountDeleteResult({
    required this.userId,
    required this.anonymizedUsername,
    required this.authDeleted,
    required this.avatarDeleted,
    required this.deletedAt,
    this.idempotent = false,
  });

  final String userId;
  final String anonymizedUsername;
  final bool authDeleted;
  final bool avatarDeleted;
  final DateTime deletedAt;
  final bool idempotent;

  factory AccountDeleteResult.fromJson(Map<String, dynamic> json) {
    return AccountDeleteResult(
      userId: (json['user_id'] ?? '').toString(),
      anonymizedUsername: (json['anonymized_username'] ?? '').toString(),
      authDeleted: json['auth_deleted'] == true,
      avatarDeleted: json['avatar_deleted'] == true,
      deletedAt:
          DateTime.tryParse((json['deleted_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      idempotent: json['idempotent'] == true,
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
    bool requestHumanReview = false,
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
      'request_human_review': requestHumanReview,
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

  /// Fetches public-safe report detail (`GET /api/v1/reports/{reportId}`).
  Future<PublicReportDetail> getReportDetail(String reportId) async {
    final uri = Uri.parse('$_baseUrl/api/v1/reports/$reportId');
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    return PublicReportDetail.fromJson(_decodeObject(response.body));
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

  /// Lists public-safe NGO cleanup projects (`GET /api/v1/cleanups`).
  Future<List<CleanupProject>> listCleanups({int limit = 50}) async {
    final uri = Uri.parse(
      '$_baseUrl/api/v1/cleanups',
    ).replace(queryParameters: {'limit': limit.toString()});
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    final decoded = _decodeObject(response.body);
    final dataRaw = decoded['data'];
    if (dataRaw is! List) return const <CleanupProject>[];
    return dataRaw
        .whereType<Map<String, dynamic>>()
        .map(CleanupProject.fromJson)
        .toList();
  }

  /// Fetches cleanup project detail (`GET /api/v1/cleanups/{projectId}`).
  Future<CleanupProject> getCleanupDetail(String projectId) async {
    final uri = Uri.parse('$_baseUrl/api/v1/cleanups/$projectId');
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    return CleanupProject.fromJson(_decodeObject(response.body));
  }

  /// Applies or volunteers for a cleanup project (`POST /api/v1/cleanups/{projectId}/apply`).
  Future<CleanupApplication> applyForCleanup({
    required String projectId,
    required String roleName,
    required String participationType,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/v1/cleanups/$projectId/apply');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'role_name': roleName,
          'participation_type': participationType,
        }),
      ),
    );
    return CleanupApplication.fromJson(_decodeObject(response.body));
  }

  /// Submits NGO/reviewer verification for a report (`POST /api/v1/reports/{reportId}/verify`).
  Future<ReportVerification> verifyReport({
    required String reportId,
    required String decision,
    String? inspectionNotes,
    String? ngoId,
  }) async {
    final payload = <String, dynamic>{
      'decision': decision,
      if (inspectionNotes != null && inspectionNotes.trim().isNotEmpty)
        'inspection_notes': inspectionNotes.trim(),
      if (ngoId != null && ngoId.trim().isNotEmpty) 'ngo_id': ngoId.trim(),
    };
    final uri = Uri.parse('$_baseUrl/api/v1/reports/$reportId/verify');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );
    return ReportVerification.fromJson(_decodeObject(response.body));
  }

  /// Proposes a cleanup project for a verified cluster (`POST /api/v1/cleanups`).
  Future<CleanupProject> createCleanupProject({
    required String clusterId,
    required String ngoId,
    required String title,
    required DateTime scheduledStart,
    required DateTime scheduledEnd,
    required String safetyRequirements,
    List<Map<String, dynamic>> participantRoles = const <Map<String, dynamic>>[],
    required double budgetInr,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/v1/cleanups');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'cluster_id': clusterId,
          'ngo_id': ngoId,
          'title': title,
          'scheduled_start': scheduledStart.toUtc().toIso8601String(),
          'scheduled_end': scheduledEnd.toUtc().toIso8601String(),
          'safety_requirements': safetyRequirements,
          'participant_roles': participantRoles,
          'budget_inr': budgetInr,
        }),
      ),
    );
    return CleanupProject.fromJson(_decodeObject(response.body));
  }

  /// Approves funding for a proposed cleanup project (`POST /api/v1/cleanups/{projectId}/approve-funding`).
  Future<CleanupProject> approveCleanupFunding(String projectId) async {
    final uri = Uri.parse('$_baseUrl/api/v1/cleanups/$projectId/approve-funding');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(uri, headers: headers),
    );
    return CleanupProject.fromJson(_decodeObject(response.body));
  }

  /// Selects or rejects a cleanup application (`PATCH /api/v1/cleanups/{projectId}/applications/{applicationId}`).
  Future<CleanupApplication> decideCleanupApplication({
    required String projectId,
    required String applicationId,
    required String status,
  }) async {
    final uri = Uri.parse(
      '$_baseUrl/api/v1/cleanups/$projectId/applications/$applicationId',
    );
    final response = await _sendWithAuth(
      (headers) => _httpClient.patch(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{'status': status}),
      ),
    );
    return CleanupApplication.fromJson(_decodeObject(response.body));
  }

  /// Records verified attendance and compensation status (`POST /api/v1/cleanups/{projectId}/attendance`).
  Future<CleanupAttendance> recordCleanupAttendance({
    required String projectId,
    required String applicationId,
    required double verifiedHours,
    required bool trainingCompleted,
    required bool certificateIssued,
    required String compensationStatus,
    required double payoutAmountInr,
    String? payoutReference,
  }) async {
    final payload = <String, dynamic>{
      'application_id': applicationId,
      'verified_hours': verifiedHours,
      'training_completed': trainingCompleted,
      'certificate_issued': certificateIssued,
      'compensation_status': compensationStatus,
      'payout_amount_inr': payoutAmountInr,
      if (payoutReference != null && payoutReference.trim().isNotEmpty)
        'payout_reference': payoutReference.trim(),
    };
    final uri = Uri.parse('$_baseUrl/api/v1/cleanups/$projectId/attendance');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );
    return CleanupAttendance.fromJson(_decodeObject(response.body));
  }

  /// Marks a cleanup project completed and triggers reassessment-needed state (`POST /api/v1/cleanups/{projectId}/complete`).
  Future<CleanupCompletion> completeCleanupProject({
    required String projectId,
    required String completionNotes,
    required String wasteHandoverSummary,
    String? afterMediaStoragePath,
  }) async {
    final payload = <String, dynamic>{
      'completion_notes': completionNotes,
      'waste_handover_summary': wasteHandoverSummary,
      if (afterMediaStoragePath != null &&
          afterMediaStoragePath.trim().isNotEmpty)
        'after_media_storage_path': afterMediaStoragePath.trim(),
    };
    final uri = Uri.parse('$_baseUrl/api/v1/cleanups/$projectId/complete');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );
    return CleanupCompletion.fromJson(_decodeObject(response.body));
  }

  /// Fetches the full user dashboard (`GET /api/v1/profile/dashboard`).
  Future<ProfileDashboard> getProfileDashboard() async {
    final uri = Uri.parse('$_baseUrl/api/v1/profile/dashboard');
    final response = await _sendWithAuth(
      (headers) => _httpClient.get(uri, headers: headers),
    );
    return ProfileDashboard.fromJson(_decodeObject(response.body));
  }

  /// Uploads a profile avatar (`POST /api/v1/profile/avatar`).
  Future<AvatarUploadResult> uploadProfileAvatar(
    List<int> bytes,
    String filename,
  ) async {
    final uri = Uri.parse('$_baseUrl/api/v1/profile/avatar');
    final response = await sendMultipartWithAuth(() async {
      final request = http.MultipartRequest('POST', uri);
      request.files.add(
        http.MultipartFile.fromBytes('image', bytes, filename: filename),
      );
      return request;
    });
    return AvatarUploadResult.fromJson(_decodeObject(response.body));
  }

  /// Deletes the user's profile avatar (`DELETE /api/v1/profile/avatar`).
  Future<bool> deleteProfileAvatar() async {
    final uri = Uri.parse('$_baseUrl/api/v1/profile/avatar');
    final response = await _sendWithAuth(
      (headers) => _httpClient.delete(uri, headers: headers),
    );
    final decoded = _decodeObject(response.body);
    return decoded['deleted'] == true;
  }

  /// Reauthenticates, anonymizes, and deletes account (`POST /api/v1/profile/delete`).
  Future<AccountDeleteResult> deleteAccount({
    required String password,
    required String confirmation,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/v1/profile/delete');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'password': password,
          'confirmation': confirmation,
        }),
      ),
    );
    return AccountDeleteResult.fromJson(_decodeObject(response.body));
  }

  /// Submits a restriction appeal (`POST /api/v1/restrictions/{restrictionId}/appeal`).
  Future<RestrictionAppealResult> submitRestrictionAppeal({
    required String restrictionId,
    required String appealReason,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/v1/restrictions/$restrictionId/appeal');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{'appeal_reason': appealReason}),
      ),
    );
    return RestrictionAppealResult.fromJson(_decodeObject(response.body));
  }

  /// Cancels a user's cleanup application (`POST /api/v1/cleanups/{projectId}/cancel`).
  Future<CleanupApplication> cancelCleanupApplication(String projectId) async {
    final uri = Uri.parse('$_baseUrl/api/v1/cleanups/$projectId/cancel');
    final response = await _sendWithAuth(
      (headers) => _httpClient.post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
      ),
    );
    return CleanupApplication.fromJson(_decodeObject(response.body));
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
