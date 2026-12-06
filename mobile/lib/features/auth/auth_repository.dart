import 'package:supabase_flutter/supabase_flutter.dart';

/// Result returned from account registration indicating whether a session is active.
class AuthSignUpResult {
  const AuthSignUpResult({required this.hasSession});

  final bool hasSession;
}

/// Auth-layer error exposed to controllers without leaking SDK internals.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Extensible authentication interface decoupled from the underlying provider.
abstract class AuthRepository {
  String? get accessToken;

  Stream<bool> get authStateChanges;

  Future<void> signIn({required String email, required String password});

  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  });

  Future<void> signOut();

  Future<String?> refreshSession();
}

/// Supabase-backed email/password implementation of [AuthRepository].
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final SupabaseClient _client;

  @override
  String? get accessToken => _client.auth.currentSession?.accessToken;

  @override
  Stream<bool> get authStateChanges => _client.auth.onAuthStateChange.map(
    (state) => state.session != null,
  );

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    try {
      await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<AuthSignUpResult> signUp({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
      );
      return AuthSignUpResult(hasSession: response.session != null);
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<String?> refreshSession() async {
    try {
      final response = await _client.auth.refreshSession();
      return response.session?.accessToken;
    } on AuthException {
      return null;
    }
  }
}
