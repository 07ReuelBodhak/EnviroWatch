import 'dart:async';

import '../../features/auth/auth_repository.dart';
import '../network/api_client.dart';

/// Isolated in-memory Demo Mode (`--dart-define=DEMO_MODE=true`).
///
/// Never connects to production Supabase or writes synthetic records to any live DB.
/// All users, NGOs, coordinates, badges, and certificates are unmistakably marked `DEMO`.
class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository({int initialUserIndex = 1})
    : _activeUserIndex = initialUserIndex.clamp(1, 3);

  int _activeUserIndex;
  bool _signedIn = true;
  final _controller = StreamController<bool>.broadcast();

  int get activeUserIndex => _activeUserIndex;

  @override
  String? get accessToken => _signedIn ? 'demo-token-$_activeUserIndex' : null;

  @override
  Stream<bool> get authStateChanges => _controller.stream;

  @override
  Future<void> signIn({required String email, required String password}) async {
    final normalized = email.trim().toLowerCase();
    if (normalized.contains('priya')) {
      _activeUserIndex = 2;
    } else if (normalized.contains('rohan')) {
      _activeUserIndex = 3;
    } else {
      _activeUserIndex = 1;
    }
    _signedIn = true;
    _controller.add(true);
  }

  @override
  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  }) async {
    await signIn(email: email, password: password);
    return const AuthSignUpResult(hasSession: true);
  }

  @override
  Future<void> signOut() async {
    _signedIn = false;
    _controller.add(false);
  }

  @override
  Future<String?> refreshSession() async => accessToken;
}

class DemoApiClient extends ApiClient {
  DemoApiClient({required this.authRepo})
    : super(
        baseUrl: 'https://demo.envirowatch.invalid',
        getAccessToken: () async => authRepo.accessToken,
        refreshSession: authRepo.refreshSession,
      );

  final DemoAuthRepository authRepo;

  static final DateTime _now = DateTime.utc(2026, 12, 6, 10, 0);

  // Simulated India coordinates (distinct from any real user location).
  static const _coastalLoc = MapPublicLocation(
    latitude: 15.5024,
    longitude: 73.7681,
  );
  static const _creekLoc = MapPublicLocation(
    latitude: 19.1364,
    longitude: 72.8122,
  );
  static const _streetLoc = MapPublicLocation(
    latitude: 26.8467,
    longitude: 80.9462,
  );

  static final List<MapHotspotFeature> _demoHotspots = [
    MapHotspotFeature(
      id: 'demo-cluster-coastal',
      publicLocation: _coastalLoc,
      extentRadiusM: 120,
      priority: 'high',
      reportCount: 4,
      categories: const ['water_pollution', 'plastic_accumulation'],
      lastUpdatedAt: _now.subtract(const Duration(hours: 3)),
      remediationStatus: 'cleanup_proposed',
      requiresReassessment: false,
      activeCleanupProjectId: 'demo-cleanup-coastal',
    ),
    MapHotspotFeature(
      id: 'demo-cluster-creek',
      publicLocation: _creekLoc,
      extentRadiusM: 150,
      priority: 'moderate',
      reportCount: 3,
      categories: const ['drain_blockage', 'plastic_accumulation'],
      lastUpdatedAt: _now.subtract(const Duration(days: 1)),
      remediationStatus: 'pending_reassessment',
      requiresReassessment: true,
      activeCleanupProjectId: 'demo-cleanup-creek',
    ),
  ];

  static final List<MapReportFeature> _demoReports = [
    MapReportFeature(
      id: 'demo-report-1',
      publicLocation: _coastalLoc,
      category: 'plastic_accumulation',
      status: 'verified',
      observedAt: _now.subtract(const Duration(hours: 5)),
    ),
    MapReportFeature(
      id: 'demo-report-2',
      publicLocation: _creekLoc,
      category: 'drain_blockage',
      status: 'verified',
      observedAt: _now.subtract(const Duration(days: 1, hours: 2)),
    ),
    MapReportFeature(
      id: 'demo-report-3',
      publicLocation: _streetLoc,
      category: 'open_dumping',
      status: 'submitted',
      observedAt: _now.subtract(const Duration(hours: 12)),
    ),
  ];

  static final Map<String, PublicReportDetail> _demoReportDetails = {
    'demo-report-1': PublicReportDetail(
      id: 'demo-report-1',
      category: 'plastic_accumulation',
      userDescription:
          '[DEMO] Dense shoreline plastic accumulation near tidal outfall.',
      status: 'verified',
      publicLocation: _coastalLoc,
      observedAt: _now.subtract(const Duration(hours: 5)),
      createdAt: _now.subtract(const Duration(hours: 5)),
      signedImageUrl: 'asset:assets/demo/demo_coastal_plastic.jpg',
      analysis: const ReportAnalysis(
        schemaVersion: '2',
        classificationStatus: 'completed',
        reportability: 'reportable',
        hazardCertainty: 'standard_observable',
        aiConfidence: 'high',
        environmentalSeverity: 'high',
        wasteRegulatoryHint: 'plastic_waste',
        observations: [
          ReportObservation(
            category: 'plastic_accumulation',
            description:
                '[DEMO] Large accumulation of single-use plastic bottles, packaging, and shoreline debris.',
            visualEvidence: [
              'Dense multi-layer plastic debris along shoreline',
              'Visible tidal water proximity',
            ],
            uncertainty: 'Exact waste mass requires on-site assessment.',
          ),
        ],
        limitations: ['Demo simulated record for hackathon presentation.'],
      ),
      reportability: 'reportable',
      hazardCertainty: 'standard_observable',
      aiConfidence: 'high',
      environmentalSeverity: 'high',
      authorDisplayLabel: 'Aarav Mehta (DEMO)',
      clusterId: 'demo-cluster-coastal',
    ),
    'demo-report-2': PublicReportDetail(
      id: 'demo-report-2',
      category: 'drain_blockage',
      userDescription:
          '[DEMO] Creek-edge plastic debris obstructing stormwater outflow.',
      status: 'verified',
      publicLocation: _creekLoc,
      observedAt: _now.subtract(const Duration(days: 1, hours: 2)),
      createdAt: _now.subtract(const Duration(days: 1, hours: 2)),
      signedImageUrl: 'asset:assets/demo/demo_creek_waste.jpg',
      analysis: const ReportAnalysis(
        schemaVersion: '2',
        classificationStatus: 'completed',
        reportability: 'reportable',
        hazardCertainty: 'standard_observable',
        aiConfidence: 'high',
        environmentalSeverity: 'moderate',
        wasteRegulatoryHint: 'municipal_solid_waste',
        observations: [
          ReportObservation(
            category: 'drain_blockage',
            description:
                '[DEMO] Mixed plastic bags and sediment obstructing coastal creek drainage.',
            visualEvidence: [
              'Plastic sediment trap at water edge',
              'Reduced flow channel',
            ],
            uncertainty: 'Subsurface blockage depth is not visible.',
          ),
        ],
        limitations: ['Demo simulated record for hackathon presentation.'],
      ),
      reportability: 'reportable',
      hazardCertainty: 'standard_observable',
      aiConfidence: 'high',
      environmentalSeverity: 'moderate',
      authorDisplayLabel: 'Rohan Kulkarni (DEMO)',
      clusterId: 'demo-cluster-creek',
    ),
    'demo-report-3': PublicReportDetail(
      id: 'demo-report-3',
      category: 'open_dumping',
      userDescription:
          '[DEMO] Roadside mixed municipal waste pile attracting stray animals.',
      status: 'submitted',
      publicLocation: _streetLoc,
      observedAt: _now.subtract(const Duration(hours: 12)),
      createdAt: _now.subtract(const Duration(hours: 12)),
      signedImageUrl: 'asset:assets/demo/demo_street_dump.jpg',
      analysis: const ReportAnalysis(
        schemaVersion: '2',
        classificationStatus: 'completed',
        reportability: 'reportable',
        hazardCertainty: 'standard_observable',
        aiConfidence: 'high',
        environmentalSeverity: 'moderate',
        wasteRegulatoryHint: 'municipal_solid_waste',
        observations: [
          ReportObservation(
            category: 'open_dumping',
            description:
                '[DEMO] Uncontained roadside mixed organic and plastic waste pile.',
            visualEvidence: [
              'Mixed municipal waste outside designated bin',
              'Visible foraging exposure',
            ],
            uncertainty: 'Subsurface leachate cannot be verified visually.',
          ),
        ],
        limitations: ['Demo simulated record for hackathon presentation.'],
      ),
      reportability: 'reportable',
      hazardCertainty: 'standard_observable',
      aiConfidence: 'high',
      environmentalSeverity: 'moderate',
      authorDisplayLabel: 'Community member',
      clusterId: null,
    ),
  };

  static final List<CleanupProject> _demoCleanups = [
    CleanupProject(
      id: 'demo-cleanup-coastal',
      clusterId: 'demo-cluster-coastal',
      ngoId: 'demo-ngo-1',
      ngoName: 'GreenCoast Civic Action (DEMO)',
      title: 'Coastal Plastic Clearing Drive (DEMO)',
      publicLocation: _coastalLoc,
      scheduledStart: _now.add(const Duration(days: 3)),
      scheduledEnd: _now.add(const Duration(days: 3, hours: 4)),
      safetyRequirements:
          'Puncture-resistant gloves, closed shoes, high-visibility vest (provided by DEMO NGO).',
      participantRoles: const [
        {'role': 'Shoreline Collector', 'slots': 12, 'stipend_inr': 450},
        {'role': 'Segregation Volunteer', 'slots': 8, 'stipend_inr': 0},
      ],
      budgetInr: 18500,
      fundingStatus: 'approved',
      projectStatus: 'open_for_registration',
      overlapReviewRequired: false,
      remediationStatus: 'cleanup_proposed',
      userIsOriginalReporter: false,
      createdAt: _now.subtract(const Duration(days: 1)),
    ),
    CleanupProject(
      id: 'demo-cleanup-creek',
      clusterId: 'demo-cluster-creek',
      ngoId: 'demo-ngo-2',
      ngoName: 'CleanWaters Initiative (DEMO)',
      title: 'Creek Outfall Desilting & Waste Recovery (DEMO)',
      publicLocation: _creekLoc,
      scheduledStart: _now.subtract(const Duration(days: 5)),
      scheduledEnd: _now.subtract(const Duration(days: 5, hours: -4)),
      safetyRequirements:
          'Waterproof boots, heavy gloves, safety briefing completed.',
      participantRoles: const [
        {'role': 'Channel Clearing Crew', 'slots': 10, 'stipend_inr': 500},
      ],
      budgetInr: 15000,
      fundingStatus: 'approved',
      projectStatus: 'completed',
      overlapReviewRequired: false,
      remediationStatus: 'pending_reassessment',
      userIsOriginalReporter: false,
      createdAt: _now.subtract(const Duration(days: 8)),
    ),
  ];

  UserProfile _profileFor(int idx) {
    switch (idx) {
      case 2:
        return UserProfile(
          id: 'demo-user-2',
          username: 'priya_demo',
          displayName: 'Priya Nair (DEMO)',
          createdAt: _now.subtract(const Duration(days: 45)),
        );
      case 3:
        return UserProfile(
          id: 'demo-user-3',
          username: 'rohan_demo',
          displayName: 'Rohan Kulkarni (DEMO)',
          createdAt: _now.subtract(const Duration(days: 60)),
        );
      case 1:
      default:
        return UserProfile(
          id: 'demo-user-1',
          username: 'aarav_demo',
          displayName: 'Aarav Mehta (DEMO)',
          createdAt: _now.subtract(const Duration(days: 30)),
        );
    }
  }

  @override
  Future<UserProfile> getProfile() async => _profileFor(authRepo.activeUserIndex);

  @override
  Future<ProfileDashboard> getProfileDashboard() async {
    final idx = authRepo.activeUserIndex;
    final profile = _profileFor(idx);
    if (idx == 2) {
      // Demo User 2: Community participant who joins NGO cleanup activities
      return ProfileDashboard(
        profile: profile,
        stats: const ProfileStats(
          verifiedReportsCount: 0,
          completedCleanupsCount: 3,
          totalVerifiedHours: 14.0,
          earnedBadgesCount: 3,
        ),
        badges: [
          BadgeItem(
            code: 'first_responder',
            category: 'cleanup',
            title: 'First Responder (DEMO)',
            description: 'Completed 1 NGO-verified community cleanup.',
            milestoneCount: 1,
            progress: 3,
            earned: true,
            earnedAt: _now.subtract(const Duration(days: 20)),
          ),
          BadgeItem(
            code: 'community_helper',
            category: 'cleanup',
            title: 'Community Helper (DEMO)',
            description: 'Complete 5 NGO-verified community cleanups.',
            milestoneCount: 5,
            progress: 3,
            earned: false,
          ),
          BadgeItem(
            code: 'safety_trained',
            category: 'training',
            title: 'Environmental Safety Trained (DEMO)',
            description: 'Completed NGO-verified safety briefing.',
            milestoneCount: 1,
            progress: 1,
            earned: true,
            earnedAt: _now.subtract(const Duration(days: 15)),
          ),
        ],
        myReports: const [],
        ngoHistory: [
          NgoActivityItem(
            projectId: 'demo-cleanup-creek',
            projectTitle: 'Creek Outfall Desilting & Waste Recovery (DEMO)',
            ngoName: 'CleanWaters Initiative (DEMO)',
            projectStatus: 'completed',
            applicationStatus: 'completed',
            participationType: 'paid_participant',
            roleName: 'Channel Clearing Crew',
            verifiedHours: 5.0,
            trainingCompleted: true,
            trainingCode: 'DEMO-SAFE-101',
            certificateIssued: true,
            compensationStatus: 'paid_verified',
            payoutAmountInr: 500,
            scheduledStart: _now.subtract(const Duration(days: 5)),
            scheduledEnd: _now.subtract(const Duration(days: 5, hours: -4)),
          ),
          NgoActivityItem(
            projectId: 'demo-cleanup-coastal',
            projectTitle: 'Coastal Plastic Clearing Drive (DEMO)',
            ngoName: 'GreenCoast Civic Action (DEMO)',
            projectStatus: 'open_for_registration',
            applicationStatus: 'confirmed',
            participationType: 'volunteer_unpaid',
            roleName: 'Segregation Volunteer',
            scheduledStart: _now.add(const Duration(days: 3)),
            scheduledEnd: _now.add(const Duration(days: 3, hours: 4)),
          ),
        ],
      );
    }
    if (idx == 3) {
      // Demo User 3: Citizen who reports hazards and has verified achievements
      return ProfileDashboard(
        profile: profile,
        stats: const ProfileStats(
          verifiedReportsCount: 5,
          completedCleanupsCount: 2,
          totalVerifiedHours: 9.0,
          earnedBadgesCount: 4,
        ),
        badges: [
          BadgeItem(
            code: 'first_observer',
            category: 'reporting',
            title: 'First Observer (DEMO)',
            description: '1 unique verified environmental incident.',
            milestoneCount: 1,
            progress: 5,
            earned: true,
            earnedAt: _now.subtract(const Duration(days: 40)),
          ),
          BadgeItem(
            code: 'community_watcher',
            category: 'reporting',
            title: 'Community Watcher (DEMO)',
            description: '5 unique verified environmental incidents.',
            milestoneCount: 5,
            progress: 5,
            earned: true,
            earnedAt: _now.subtract(const Duration(days: 4)),
          ),
          BadgeItem(
            code: 'first_responder',
            category: 'cleanup',
            title: 'First Responder (DEMO)',
            description: 'Completed 1 NGO-verified community cleanup.',
            milestoneCount: 1,
            progress: 2,
            earned: true,
            earnedAt: _now.subtract(const Duration(days: 10)),
          ),
          BadgeItem(
            code: 'cleanup_contributor',
            category: 'training',
            title: 'Community Cleanup Contributor (DEMO)',
            description: 'Verified NGO cleanup training & participation.',
            milestoneCount: 1,
            progress: 1,
            earned: true,
            earnedAt: _now.subtract(const Duration(days: 10)),
          ),
        ],
        myReports: [
          MyReportItem(
            id: 'demo-report-2',
            category: 'drain_blockage',
            status: 'verified',
            reportability: 'reportable',
            publicLocation: _creekLoc,
            observedAt: _now.subtract(const Duration(days: 1, hours: 2)),
            createdAt: _now.subtract(const Duration(days: 1, hours: 2)),
            clusterId: 'demo-cluster-creek',
          ),
        ],
        ngoHistory: [
          NgoActivityItem(
            projectId: 'demo-cleanup-creek',
            projectTitle: 'Creek Outfall Desilting & Waste Recovery (DEMO)',
            ngoName: 'CleanWaters Initiative (DEMO)',
            projectStatus: 'completed',
            applicationStatus: 'completed',
            participationType: 'volunteer_unpaid',
            roleName: 'Field Volunteer (Original Reporter)',
            verifiedHours: 4.5,
            trainingCompleted: true,
            trainingCode: 'DEMO-SAFE-101',
            certificateIssued: true,
            compensationStatus: 'not_applicable',
            scheduledStart: _now.subtract(const Duration(days: 5)),
            scheduledEnd: _now.subtract(const Duration(days: 5, hours: -4)),
          ),
        ],
      );
    }

    // Demo User 1: Citizen who submits environmental reports
    return ProfileDashboard(
      profile: profile,
      stats: const ProfileStats(
        verifiedReportsCount: 3,
        completedCleanupsCount: 0,
        totalVerifiedHours: 0.0,
        earnedBadgesCount: 1,
      ),
      badges: [
        BadgeItem(
          code: 'first_observer',
          category: 'reporting',
          title: 'First Observer (DEMO)',
          description: '1 unique verified environmental incident.',
          milestoneCount: 1,
          progress: 3,
          earned: true,
          earnedAt: _now.subtract(const Duration(days: 12)),
        ),
        const BadgeItem(
          code: 'community_watcher',
          category: 'reporting',
          title: 'Community Watcher (DEMO)',
          description: '5 unique verified environmental incidents.',
          milestoneCount: 5,
          progress: 3,
          earned: false,
        ),
      ],
      myReports: [
        MyReportItem(
          id: 'demo-report-1',
          category: 'plastic_accumulation',
          status: 'verified',
          reportability: 'reportable',
          publicLocation: _coastalLoc,
          observedAt: _now.subtract(const Duration(hours: 5)),
          createdAt: _now.subtract(const Duration(hours: 5)),
          clusterId: 'demo-cluster-coastal',
        ),
      ],
      ngoHistory: const [],
    );
  }

  @override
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
    final hotspots = _demoHotspots
        .where((h) {
          final lat = h.publicLocation.latitude;
          final lng = h.publicLocation.longitude;
          final inBox =
              lat >= minLat && lat <= maxLat && lng >= minLng && lng <= maxLng;
          if (!inBox) return false;
          if (priorities != null &&
              priorities.isNotEmpty &&
              !priorities.contains(h.priority)) {
            return false;
          }
          if (categories != null &&
              categories.isNotEmpty &&
              !h.categories.any(categories.contains)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    final reports = _demoReports
        .where((r) {
          final lat = r.publicLocation.latitude;
          final lng = r.publicLocation.longitude;
          final inBox =
              lat >= minLat && lat <= maxLat && lng >= minLng && lng <= maxLng;
          if (!inBox) return false;
          if (categories != null &&
              categories.isNotEmpty &&
              !categories.contains(r.category)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    return MapFeaturesResult(
      hotspots: hotspots,
      reports: reports,
      isStale: false,
    );
  }

  @override
  Future<HotspotDetail> getHotspotDetail(String hotspotId) async {
    if (hotspotId == 'demo-cluster-creek') {
      return HotspotDetail(
        id: 'demo-cluster-creek',
        status: 'active',
        primaryCategory: 'drain_blockage',
        publicLocation: _creekLoc,
        extentRadiusM: 150,
        reportCount: 3,
        distinctUserCount: 2,
        priority: 'moderate',
        rationale:
            '[DEMO] 3 verified reports from 2 distinct contributors indicate stormwater drain obstruction.',
        limitations: const [
          'Simulated DEMO cluster for hackathon review.',
          'Post-cleanup reassessment is still required.',
        ],
        reportIds: const ['demo-report-2'],
        startedAt: _now.subtract(const Duration(days: 2)),
        lastObservedAt: _now.subtract(const Duration(days: 1)),
        remediationStatus: 'pending_reassessment',
        requiresReassessment: true,
        activeCleanupProjectId: 'demo-cleanup-creek',
      );
    }
    return HotspotDetail(
      id: 'demo-cluster-coastal',
      status: 'active',
      primaryCategory: 'plastic_accumulation',
      publicLocation: _coastalLoc,
      extentRadiusM: 120,
      reportCount: 4,
      distinctUserCount: 3,
      priority: 'high',
      rationale:
          '[DEMO] 4 verified reports from 3 distinct contributors show dense coastal plastic accumulation.',
      limitations: const ['Simulated DEMO cluster for hackathon review.'],
      reportIds: const ['demo-report-1'],
      startedAt: _now.subtract(const Duration(days: 1)),
      lastObservedAt: _now.subtract(const Duration(hours: 3)),
      remediationStatus: 'cleanup_proposed',
      requiresReassessment: false,
      activeCleanupProjectId: 'demo-cleanup-coastal',
    );
  }

  @override
  Future<PublicReportDetail> getReportDetail(String reportId) async {
    return _demoReportDetails[reportId] ?? _demoReportDetails.values.first;
  }

  @override
  Future<List<CleanupProject>> listCleanups({int limit = 50}) async {
    return _demoCleanups.take(limit).toList(growable: false);
  }

  @override
  Future<CleanupProject> getCleanupDetail(String projectId) async {
    final project = _demoCleanups.firstWhere(
      (p) => p.id == projectId,
      orElse: () => _demoCleanups.first,
    );
    final isOriginal =
        (authRepo.activeUserIndex == 1 && project.id == 'demo-cleanup-coastal') ||
        (authRepo.activeUserIndex == 3 && project.id == 'demo-cleanup-creek');
    return CleanupProject(
      id: project.id,
      clusterId: project.clusterId,
      ngoId: project.ngoId,
      ngoName: project.ngoName,
      title: project.title,
      publicLocation: project.publicLocation,
      scheduledStart: project.scheduledStart,
      scheduledEnd: project.scheduledEnd,
      safetyRequirements: project.safetyRequirements,
      participantRoles: project.participantRoles,
      budgetInr: project.budgetInr,
      fundingStatus: project.fundingStatus,
      projectStatus: project.projectStatus,
      overlapReviewRequired: project.overlapReviewRequired,
      remediationStatus: project.remediationStatus,
      userIsOriginalReporter: isOriginal,
      createdAt: project.createdAt,
    );
  }

  @override
  Future<List<AlertItem>> listAlerts({int limit = 50}) async {
    return [
      AlertItem(
        id: 'demo-alert-1',
        clusterId: 'demo-cluster-coastal',
        assessmentId: 'demo-assessment-1',
        title: '[DEMO] Coastal Plastic Hotspot Updated',
        body:
            'GreenCoast Civic Action (DEMO) proposed a community cleanup opportunity.',
        status: 'unread',
        createdAt: _now.subtract(const Duration(hours: 2)),
      ),
    ];
  }

  @override
  Future<AlertPreferences> getAlertPreferences() async {
    return AlertPreferences(
      userId: 'demo-user-${authRepo.activeUserIndex}',
      alertsEnabled: true,
      homeLocationApprox: _coastalLoc,
      radiusM: 2000,
      categories: const ['plastic_accumulation', 'drain_blockage'],
      updatedAt: _now,
    );
  }
}
