import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import 'auth_repository.dart';

enum AuthStatus {
  unknown,
  unauthenticated,
  awaitingEmailConfirmation,
  authenticatedNeedsProfile,
  authenticatedReady,
  profileCheckFailed,
}

/// Coordinates authentication state and backend profile onboarding checks.
class AuthController extends ChangeNotifier {
  AuthController({
    required this._authRepository,
    required this._apiClient,
  });

  final AuthRepository _authRepository;
  final ApiClient _apiClient;

  StreamSubscription<bool>? _authSub;
  Future<void>? _inFlightProfileCheck;

  AuthStatus _status = AuthStatus.unknown;
  AuthStatus get status => _status;

  UserProfile? _profile;
  UserProfile? get profile => _profile;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  String? _pendingEmail;
  String? get pendingEmail => _pendingEmail;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  /// Resolves cold-start auth state and listens for subsequent session changes.
  Future<void> initialize() async {
    _authSub ??= _authRepository.authStateChanges.listen(_onAuthStateChanged);

    final token = _authRepository.accessToken;
    if (token == null || token.isEmpty) {
      _status = AuthStatus.unauthenticated;
      _profile = null;
      notifyListeners();
      return;
    }

    await _checkProfile();
  }

  void _onAuthStateChanged(bool hasSession) {
    if (!hasSession) {
      if (_status != AuthStatus.awaitingEmailConfirmation) {
        _status = AuthStatus.unauthenticated;
        _profile = null;
        _errorMessage = null;
        notifyListeners();
      }
      return;
    }

    if (_isBusy) return;

    if (_status == AuthStatus.unauthenticated ||
        _status == AuthStatus.unknown ||
        _status == AuthStatus.awaitingEmailConfirmation) {
      unawaited(_checkProfile());
    }
  }

  Future<bool> signIn({required String email, required String password}) async {
    _isBusy = true;
    _errorMessage = null;
    _pendingEmail = null;
    notifyListeners();

    try {
      await _authRepository.signIn(email: email, password: password);
      await _checkProfile();
      return _status == AuthStatus.authenticatedReady ||
          _status == AuthStatus.authenticatedNeedsProfile;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      _status = AuthStatus.unauthenticated;
      return false;
    } catch (_) {
      _errorMessage = 'Unable to sign in right now. Please try again.';
      _status = AuthStatus.unauthenticated;
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> signUp({required String email, required String password}) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _authRepository.signUp(
        email: email,
        password: password,
      );
      if (!result.hasSession) {
        _pendingEmail = email.trim();
        _status = AuthStatus.awaitingEmailConfirmation;
        return true;
      }

      _pendingEmail = null;
      await _checkProfile();
      return _status == AuthStatus.authenticatedReady ||
          _status == AuthStatus.authenticatedNeedsProfile;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      _status = AuthStatus.unauthenticated;
      return false;
    } catch (_) {
      _errorMessage = 'Unable to create account right now. Please try again.';
      _status = AuthStatus.unauthenticated;
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Retries `GET /api/v1/profile` when [status] is [AuthStatus.profileCheckFailed].
  Future<void> retryProfileCheck() async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _checkProfile();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void returnToSignIn() {
    _pendingEmail = null;
    _errorMessage = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  void setProfileReady(UserProfile profile) {
    _profile = profile;
    _errorMessage = null;
    _status = AuthStatus.authenticatedReady;
    notifyListeners();
  }

  Future<void> signOut() async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authRepository.signOut();
    } finally {
      _profile = null;
      _pendingEmail = null;
      _status = AuthStatus.unauthenticated;
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> _checkProfile() {
    return _inFlightProfileCheck ??= _runProfileCheck().whenComplete(() {
      _inFlightProfileCheck = null;
    });
  }

  Future<void> _runProfileCheck() async {
    try {
      final profile = await _apiClient.getProfile();
      if (profile == null) {
        _profile = null;
        _errorMessage = null;
        _status = AuthStatus.authenticatedNeedsProfile;
      } else {
        _profile = profile;
        _errorMessage = null;
        _status = AuthStatus.authenticatedReady;
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _profile = null;
        _errorMessage = 'Your session expired. Please sign in again.';
        _status = AuthStatus.unauthenticated;
      } else {
        // Preserve active session on offline/timeout/5xx so user can retry.
        _errorMessage = e.message;
        _status = AuthStatus.profileCheckFailed;
      }
    } catch (_) {
      _errorMessage = 'Could not verify your profile. Please try again.';
      _status = AuthStatus.profileCheckFailed;
    } finally {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }
}
