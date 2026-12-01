import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_env.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/services/hive_cache_service.dart';
import '../../../core/services/supabase_client_provider.dart';
import '../../quota/data/entitlement_service.dart';

class AuthRepository {
  AuthRepository({
    required this.supabase,
    required this.env,
    required this.entitlementService,
  });

  final SupabaseClient supabase;
  final AppEnv env;
  final EntitlementService entitlementService;

  Future<void>? _googleInitFuture;

  Stream<AuthState> get authStateChanges => supabase.auth.onAuthStateChange;

  User? get currentUser => supabase.auth.currentUser;

  Future<void> _ensureGoogleInitialized() {
    return _googleInitFuture ??= GoogleSignIn.instance.initialize(
      serverClientId: env.googleWebClientId,
    );
  }

  /// Native Google Sign-In -> Supabase `signInWithIdToken` + RevenueCat login.
  Future<AuthResponse> signInWithGoogle() async {
    await _ensureGoogleInitialized();
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const AuthException(
        'Google Sign-In did not return an ID token. Check GOOGLE_WEB_CLIENT_ID.',
      );
    }

    String? accessToken;
    try {
      final authz = await account.authorizationClient
          .authorizationForScopes(const <String>['email', 'profile']);
      accessToken = authz?.accessToken;
    } catch (e) {
      debugPrint('[AuthRepository] Optional accessToken lookup skipped: $e');
    }

    final response = await supabase.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: accessToken,
    );

    final user = response.user;
    if (user != null) {
      await entitlementService.configureRevenueCatIfNeeded(userId: user.id);
    }
    return response;
  }

  Future<AuthResponse> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final response = await supabase.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    final user = response.user;
    if (user != null) {
      await entitlementService.configureRevenueCatIfNeeded(userId: user.id);
    }
    return response;
  }

  Future<AuthResponse> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    final response = await supabase.auth.signUp(
      email: email.trim(),
      password: password,
    );
    final user = response.user;
    if (user != null) {
      await entitlementService.configureRevenueCatIfNeeded(userId: user.id);
    }
    return response;
  }

  Future<void> signOut() async {
    await HiveCacheService.clearUserData();
    await entitlementService.logOutRevenueCat();
    try {
      await _ensureGoogleInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await supabase.auth.signOut();
  }

  /// Calls `delete-account` Edge Function, wipes local Hive user caches,
  /// logs out RevenueCat & Google, while preserving `notegenius_device_hash_v1`.
  Future<void> deleteAccount() async {
    final response = await supabase.functions.invoke(
      AppConstants.fnDeleteAccount,
      body: const <String, dynamic>{},
    );

    if (response.status >= 400) {
      final errMsg = (response.data is Map && response.data['error'] != null)
          ? response.data['error'].toString()
          : 'Account deletion failed (HTTP ${response.status}).';
      throw AuthException(errMsg);
    }

    await HiveCacheService.clearUserData();
    await entitlementService.logOutRevenueCat();
    try {
      await _ensureGoogleInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await supabase.auth.signOut();
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    supabase: ref.watch(supabaseClientProvider),
    env: ref.watch(appEnvProvider),
    entitlementService: ref.watch(entitlementServiceProvider),
  );
});
