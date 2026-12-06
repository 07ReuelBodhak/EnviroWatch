import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import '../auth/auth_controller.dart';

/// Manages profile validation, upsert calls, and inline 409 username conflicts.
class ProfileController extends ChangeNotifier {
  ProfileController({
    required this._apiClient,
    required this._authController,
  });

  final ApiClient _apiClient;
  final AuthController _authController;

  static final RegExp usernameRegex = RegExp(r'^[a-zA-Z0-9_.-]{3,32}$');

  bool _isSaving = false;
  bool get isSaving => _isSaving;

  String? _usernameError;
  String? get usernameError => _usernameError;

  String? _generalError;
  String? get generalError => _generalError;

  static String? validateUsername(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Username is required.';
    }
    if (!usernameRegex.hasMatch(trimmed)) {
      return 'Use 3-32 characters: letters, numbers, _, ., or -.';
    }
    return null;
  }

  static String? validateDisplayName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length > 100) {
      return 'Display name must be 100 characters or fewer.';
    }
    return null;
  }

  void clearErrors() {
    if (_usernameError == null && _generalError == null) return;
    _usernameError = null;
    _generalError = null;
    notifyListeners();
  }

  Future<bool> saveProfile({
    required String username,
    String? displayName,
  }) async {
    _isSaving = true;
    _usernameError = null;
    _generalError = null;
    notifyListeners();

    try {
      final profile = await _apiClient.upsertProfile(
        username: username,
        displayName: displayName,
      );
      _authController.setProfileReady(profile);
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 409 || e.code == 'REPORT_CONFLICT') {
        _usernameError = 'This username is already taken. Choose another.';
      } else {
        _generalError = e.message;
      }
      return false;
    } catch (_) {
      _generalError = 'Unable to save your profile. Please try again.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }
}
