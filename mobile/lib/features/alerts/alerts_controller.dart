import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import '../report/location_service.dart';

/// Manages the in-app alert inbox and opt-in proximity alert preferences.
class AlertsController extends ChangeNotifier {
  AlertsController({
    required this.apiClient,
    required this.locationService,
  });

  final ApiClient apiClient;
  final LocationService locationService;

  bool _isLoading = false;
  bool _isSavingPreferences = false;
  String? _errorMessage;
  String? _preferencesError;
  List<AlertItem> _alerts = const [];
  AlertPreferences? _preferences;
  bool _disposed = false;

  bool get isLoading => _isLoading;
  bool get isSavingPreferences => _isSavingPreferences;
  String? get errorMessage => _errorMessage;
  String? get preferencesError => _preferencesError;
  List<AlertItem> get alerts => _alerts;
  AlertPreferences? get preferences => _preferences;
  int get unreadCount => _alerts.where((a) => a.isUnread).length;

  /// Loads alerts and preferences from the backend.
  Future<void> initialize() => refresh();

  /// Reloads alerts and preferences.
  Future<void> refresh() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        apiClient.listAlerts(),
        apiClient.getAlertPreferences(),
      ]);
      if (_disposed) return;
      _alerts = results[0] as List<AlertItem>;
      _preferences = results[1] as AlertPreferences;
      _isLoading = false;
      _errorMessage = null;
      notifyListeners();
    } on ApiException catch (e) {
      if (_disposed) return;
      _isLoading = false;
      _errorMessage = e.message;
      notifyListeners();
    } catch (_) {
      if (_disposed) return;
      _isLoading = false;
      _errorMessage = 'Unable to load alerts. Please try again.';
      notifyListeners();
    }
  }

  /// Marks an unread alert as read via `PATCH /api/v1/alerts/{alertId}/read`.
  Future<void> markAsRead(String alertId) async {
    final index = _alerts.indexWhere((a) => a.id == alertId);
    if (index == -1) return;
    if (!_alerts[index].isUnread) return;

    try {
      final updated = await apiClient.markAlertRead(alertId);
      if (_disposed) return;
      final next = List<AlertItem>.from(_alerts);
      next[index] = updated;
      _alerts = next;
      notifyListeners();
    } on ApiException catch (e) {
      if (_disposed) return;
      _errorMessage = e.message;
      notifyListeners();
    } catch (_) {
      if (_disposed) return;
      _errorMessage = 'Unable to update alert status.';
      notifyListeners();
    }
  }

  /// Captures current foreground GPS coordinates for alert preferences.
  Future<LocationFix?> captureCurrentLocation() {
    return locationService.getCurrentLocation();
  }

  /// Validates and persists opt-in alert preferences.
  ///
  /// Never invents `homeLatitude`/`homeLongitude`. Blocks enabling alerts when
  /// explicit coordinates are missing.
  Future<bool> savePreferences({
    required bool alertsEnabled,
    double? homeLatitude,
    double? homeLongitude,
    required int radiusM,
    required List<String> categories,
  }) async {
    if (alertsEnabled && (homeLatitude == null || homeLongitude == null)) {
      _preferencesError =
          'Capture your current GPS location before enabling proximity alerts.';
      notifyListeners();
      return false;
    }

    _isSavingPreferences = true;
    _preferencesError = null;
    notifyListeners();

    try {
      final updated = await apiClient.updateAlertPreferences(
        alertsEnabled: alertsEnabled,
        homeLatitude: homeLatitude,
        homeLongitude: homeLongitude,
        radiusM: radiusM,
        categories: categories,
      );
      if (_disposed) return false;
      _preferences = updated;
      _isSavingPreferences = false;
      _preferencesError = null;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (_disposed) return false;
      _isSavingPreferences = false;
      _preferencesError = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      if (_disposed) return false;
      _isSavingPreferences = false;
      _preferencesError = 'Unable to save alert preferences.';
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
