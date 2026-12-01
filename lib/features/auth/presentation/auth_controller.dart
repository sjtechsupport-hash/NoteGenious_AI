import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/supabase_client_provider.dart';
import '../../../core/utils/user_error_message.dart';
import '../../notes/presentation/notes_controller.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../data/auth_repository.dart';

final authUserStreamProvider = StreamProvider<User?>((ref) async* {
  final client = ref.watch(supabaseClientProvider);
  yield client.auth.currentUser;
  await for (final event in client.auth.onAuthStateChange) {
    yield event.session?.user;
  }
});

class AuthController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<void> signInWithGoogle() async {
    state = const AsyncLoading();
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
      ref.invalidate(quotaNotifierProvider);
      ref.invalidate(notesControllerProvider);
      state = const AsyncData(null);
    } catch (e, st) {
      if (isUserCancelledError(e)) {
        state = const AsyncData(null);
        return;
      }
      state = AsyncError(e, st);
    }
  }

  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(authRepositoryProvider).signInWithEmail(
            email: email,
            password: password,
          );
      ref.invalidate(quotaNotifierProvider);
      ref.invalidate(notesControllerProvider);
    });
  }

  Future<void> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(authRepositoryProvider).signUpWithEmail(
            email: email,
            password: password,
          );
      ref.invalidate(quotaNotifierProvider);
      ref.invalidate(notesControllerProvider);
    });
  }

  Future<void> signOut() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(authRepositoryProvider).signOut();
      ref.invalidate(quotaNotifierProvider);
      ref.invalidate(notesControllerProvider);
    });
  }

  Future<void> deleteAccount() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(authRepositoryProvider).deleteAccount();
      ref.invalidate(quotaNotifierProvider);
      ref.invalidate(notesControllerProvider);
    });
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AsyncValue<void>>(AuthController.new);
