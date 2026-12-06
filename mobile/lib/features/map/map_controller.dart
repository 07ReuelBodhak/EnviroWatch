import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../core/network/api_client.dart';
import '../report/location_service.dart';

/// Clamped geographic bounding box for `/api/v1/map/features`.
@immutable
class MapViewportBounds {
  const MapViewportBounds({
    required this.minLat,
    required this.minLng,
    required this.maxLat,
    required this.maxLng,
  });

  final double minLat;
  final double minLng;
  final double maxLat;
  final double maxLng;

  double get latSpan => maxLat - minLat;
  double get lngSpan => maxLng - minLng;

  factory MapViewportBounds.clamped({
    required double minLat,
    required double minLng,
    required double maxLat,
    required double maxLng,
  }) {
    final cMinLat = minLat.clamp(-90.0, 90.0);
    final cMaxLat = maxLat.clamp(-90.0, 90.0);
    final cMinLng = minLng.clamp(-180.0, 180.0);
    final cMaxLng = maxLng.clamp(-180.0, 180.0);
    return MapViewportBounds(
      minLat: cMinLat <= cMaxLat ? cMinLat : cMaxLat,
      minLng: cMinLng <= cMaxLng ? cMinLng : cMaxLng,
      maxLat: cMaxLat >= cMinLat ? cMaxLat : cMinLat,
      maxLng: cMaxLng >= cMinLng ? cMaxLng : cMinLng,
    );
  }
}

/// Manages viewport-based risk map state, debounced fetches, and filters.
class MapController extends ChangeNotifier {
  MapController({
    required this.apiClient,
    required this.locationService,
  });

  static const LatLng indiaCenter = LatLng(20.5937, 78.9629);
  static const double indiaZoom = 4.6;
  static const double userZoom = 13.5;
  static const double maxSpanDegrees = 10.0;
  static const Duration debounceDuration = Duration(milliseconds: 350);

  final ApiClient apiClient;
  final LocationService locationService;

  LatLng _initialCenter = indiaCenter;
  double _initialZoom = indiaZoom;
  LatLng? _userLocation;
  double? _userLocationAccuracyM;
  bool _locationUnavailable = false;
  bool _hasInitializedLocation = false;
  bool _isLoading = false;
  bool _isLocating = false;
  bool _requiresZoomIn = false;
  String? _errorMessage;
  String? _tileErrorMessage;
  List<MapHotspotFeature> _hotspots = const [];
  List<MapReportFeature> _reports = const [];
  final Set<String> _selectedCategories = <String>{};
  final Set<String> _selectedPriorities = <String>{};
  MapViewportBounds? _currentBounds;

  int _requestSeq = 0;
  Timer? _debounceTimer;
  bool _disposed = false;

  LatLng get initialCenter => _initialCenter;
  double get initialZoom => _initialZoom;
  LatLng? get userLocation => _userLocation;
  double? get userLocationAccuracyM => _userLocationAccuracyM;
  bool get locationUnavailable => _locationUnavailable;
  bool get hasInitializedLocation => _hasInitializedLocation;
  bool get isLoading => _isLoading;
  bool get isLocating => _isLocating;
  bool get requiresZoomIn => _requiresZoomIn;
  String? get errorMessage => _errorMessage;
  String? get tileErrorMessage => _tileErrorMessage;
  List<MapHotspotFeature> get hotspots => _hotspots;
  List<MapReportFeature> get reports => _reports;
  Set<String> get selectedCategories => Set.unmodifiable(_selectedCategories);
  Set<String> get selectedPriorities => Set.unmodifiable(_selectedPriorities);
  MapViewportBounds? get currentBounds => _currentBounds;

  bool get isEmpty =>
      !_isLoading &&
      !_requiresZoomIn &&
      _errorMessage == null &&
      _hotspots.isEmpty &&
      _reports.isEmpty;

  /// Checks foreground GPS once on load; falls back to India geographic center.
  Future<LatLng?> initialize() async {
    final fix = await locationService.getCurrentLocation();
    if (_disposed) return null;

    if (fix != null) {
      _userLocation = LatLng(fix.latitude, fix.longitude);
      _userLocationAccuracyM = fix.accuracyM;
      _locationUnavailable = false;
      _initialCenter = _userLocation!;
      _initialZoom = userZoom;
    } else {
      _userLocation = null;
      _userLocationAccuracyM = null;
      _locationUnavailable = true;
      _initialCenter = indiaCenter;
      _initialZoom = indiaZoom;
    }
    _hasInitializedLocation = true;
    notifyListeners();
    return fix != null ? _initialCenter : null;
  }

  /// Requests current foreground GPS to center the map on the user.
  Future<LatLng?> centerOnUserLocation() async {
    _isLocating = true;
    notifyListeners();
    try {
      final fix = await locationService.getCurrentLocation();
      if (_disposed) return null;
      if (fix == null) {
        _locationUnavailable = true;
        return null;
      }
      _userLocation = LatLng(fix.latitude, fix.longitude);
      _userLocationAccuracyM = fix.accuracyM;
      _locationUnavailable = false;
      return _userLocation;
    } finally {
      if (!_disposed) {
        _isLocating = false;
        notifyListeners();
      }
    }
  }

  /// Updates the active viewport bounds, enforcing the 10-degree span guard.
  void onViewportChanged({
    required double minLat,
    required double minLng,
    required double maxLat,
    required double maxLng,
  }) {
    final bounds = MapViewportBounds.clamped(
      minLat: minLat,
      minLng: minLng,
      maxLat: maxLat,
      maxLng: maxLng,
    );
    _currentBounds = bounds;

    if (bounds.latSpan > maxSpanDegrees || bounds.lngSpan > maxSpanDegrees) {
      _debounceTimer?.cancel();
      _requestSeq++;
      _requiresZoomIn = true;
      _isLoading = false;
      _errorMessage = null;
      _hotspots = const [];
      _reports = const [];
      notifyListeners();
      return;
    }

    _requiresZoomIn = false;
    _scheduleFetch(bounds);
  }

  void toggleCategory(String category) {
    if (_selectedCategories.contains(category)) {
      _selectedCategories.remove(category);
    } else {
      _selectedCategories.add(category);
    }
    notifyListeners();
    final bounds = _currentBounds;
    if (bounds != null && !_requiresZoomIn) {
      _scheduleFetch(bounds);
    }
  }

  void togglePriority(String priority) {
    if (_selectedPriorities.contains(priority)) {
      _selectedPriorities.remove(priority);
    } else {
      _selectedPriorities.add(priority);
    }
    notifyListeners();
    final bounds = _currentBounds;
    if (bounds != null && !_requiresZoomIn) {
      _scheduleFetch(bounds);
    }
  }

  void clearFilters() {
    if (_selectedCategories.isEmpty && _selectedPriorities.isEmpty) return;
    _selectedCategories.clear();
    _selectedPriorities.clear();
    notifyListeners();
    final bounds = _currentBounds;
    if (bounds != null && !_requiresZoomIn) {
      _scheduleFetch(bounds);
    }
  }

  /// Retries loading features for the current bounded viewport.
  Future<void> retry() async {
    final bounds = _currentBounds;
    if (bounds == null || _requiresZoomIn) return;
    _debounceTimer?.cancel();
    await _fetchFeatures(bounds);
  }

  /// Records an OSM tile-loading failure separately from backend API errors.
  void reportTileError() {
    if (_disposed || _tileErrorMessage != null) return;
    _tileErrorMessage = 'Map tiles unavailable. Incident markers remain active.';
    notifyListeners();
  }

  /// Clears any transient OSM tile-loading notice.
  void clearTileError() {
    if (_disposed || _tileErrorMessage == null) return;
    _tileErrorMessage = null;
    notifyListeners();
  }

  /// Fetches public-safe hotspot details from the backend.
  Future<HotspotDetail> fetchHotspotDetail(String hotspotId) {
    return apiClient.getHotspotDetail(hotspotId);
  }

  /// Fetches public-safe individual report details from the backend.
  Future<PublicReportDetail> fetchReportDetail(String reportId) {
    return apiClient.getReportDetail(reportId);
  }

  void _scheduleFetch(MapViewportBounds bounds) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      if (!_disposed) {
        _fetchFeatures(bounds);
      }
    });
  }

  Future<void> _fetchFeatures(MapViewportBounds bounds) async {
    final seq = ++_requestSeq;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await apiClient.getMapFeatures(
        minLat: bounds.minLat,
        minLng: bounds.minLng,
        maxLat: bounds.maxLat,
        maxLng: bounds.maxLng,
        categories: _selectedCategories.isEmpty
            ? null
            : _selectedCategories.toList(growable: false),
        priorities: _selectedPriorities.isEmpty
            ? null
            : _selectedPriorities.toList(growable: false),
      );
      if (_disposed || seq != _requestSeq) return;
      _hotspots = result.hotspots;
      _reports = result.reports;
      _isLoading = false;
      _errorMessage = null;
      notifyListeners();
    } on ApiException catch (e) {
      if (_disposed || seq != _requestSeq) return;
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
    } catch (_) {
      if (_disposed || seq != _requestSeq) return;
      _isLoading = false;
      _errorMessage = 'Unable to load map features. Please try again.';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    super.dispose();
  }
}
