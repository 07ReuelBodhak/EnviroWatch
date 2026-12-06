import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';

/// Manages profile dashboard data, avatar upload/removal, restriction appeals, and account deletion.
class ProfileDashboardController extends ChangeNotifier {
  ProfileDashboardController({
    required this._apiClient,
    required this._authController,
  });

  final ApiClient _apiClient;
  final AuthController _authController;

  ProfileDashboard? _dashboard;
  ProfileDashboard? get dashboard => _dashboard;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  String? _actionError;
  String? get actionError => _actionError;

  ActiveRestriction? get activeRestriction {
    final restriction = _dashboard?.activeRestriction;
    if (restriction == null) return null;
    if (!restriction.isCurrentlyActive) return null;
    return restriction;
  }

  bool get isRestricted => activeRestriction != null;

  void clearActionError() {
    if (_actionError == null) return;
    _actionError = null;
    notifyListeners();
  }

  Future<void> initialize() async {
    if (_dashboard != null || _isLoading) return;
    await loadDashboard();
  }

  Future<void> loadDashboard() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _apiClient.getProfileDashboard();
      _dashboard = result;
      _authController.setProfileReady(result.profile);
    } on ApiException catch (e) {
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Unable to load profile dashboard. Please try again.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> uploadAvatar(List<int> bytes, String filename) async {
    _isBusy = true;
    _actionError = null;
    notifyListeners();

    try {
      await _apiClient.uploadProfileAvatar(bytes, filename);
      await _refreshSilently();
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Unable to upload avatar. Please try again.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> removeAvatar() async {
    _isBusy = true;
    _actionError = null;
    notifyListeners();

    try {
      await _apiClient.deleteProfileAvatar();
      await _refreshSilently();
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Unable to remove avatar. Please try again.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> submitAppeal({
    required String restrictionId,
    required String appealReason,
  }) async {
    _isBusy = true;
    _actionError = null;
    notifyListeners();

    try {
      await _apiClient.submitRestrictionAppeal(
        restrictionId: restrictionId,
        appealReason: appealReason,
      );
      await _refreshSilently();
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Unable to submit appeal. Please try again.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> cancelCleanupApplication(String projectId) async {
    _isBusy = true;
    _actionError = null;
    notifyListeners();

    try {
      await _apiClient.cancelCleanupApplication(projectId);
      await _refreshSilently();
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Unable to cancel application. Please try again.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> deleteAccount({
    required String password,
    required String confirmation,
  }) async {
    _isBusy = true;
    _actionError = null;
    notifyListeners();

    try {
      await _apiClient.deleteAccount(
        password: password,
        confirmation: confirmation,
      );
      await _authController.signOut();
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Unable to delete account. Please try again.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> _refreshSilently() async {
    try {
      final result = await _apiClient.getProfileDashboard();
      _dashboard = result;
      _authController.setProfileReady(result.profile);
    } catch (_) {
      // Keep existing dashboard state if silent refresh fails.
    }
  }
}
