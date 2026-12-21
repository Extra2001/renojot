import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/providers.dart';

class AuthState {
  const AuthState({
    this.user,
    this.isInitializing = true,
    this.isBusy = false,
    this.errorMessage,
    this.serverUrl = '',
    this.pendingInviteCode = '',
  });

  final UserProfile? user;
  final bool isInitializing;
  final bool isBusy;
  final String? errorMessage;
  final String serverUrl;
  final String pendingInviteCode;

  bool get isAuthenticated => user != null;

  AuthState copyWith({
    UserProfile? user,
    bool clearUser = false,
    bool? isInitializing,
    bool? isBusy,
    String? errorMessage,
    bool clearError = false,
    String? serverUrl,
    String? pendingInviteCode,
  }) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      isInitializing: isInitializing ?? this.isInitializing,
      isBusy: isBusy ?? this.isBusy,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      serverUrl: serverUrl ?? this.serverUrl,
      pendingInviteCode: pendingInviteCode ?? this.pendingInviteCode,
    );
  }
}

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    final repo = ref.watch(authRepositoryProvider);
    final prefs = ref.watch(sharedPreferencesProvider);
    final pendingInvite = prefs.getString(AppConfig.prefPendingInviteKey) ?? '';

    final initial = AuthState(
      user: repo.currentUser,
      isInitializing: repo.hasStoredSession,
      serverUrl: repo.baseUrl,
      pendingInviteCode: pendingInvite,
    );

    if (repo.hasStoredSession) {
      Future.microtask(_restore);
    }
    return initial;
  }

  Future<void> _restore() async {
    final repo = ref.read(authRepositoryProvider);
    final refreshed = await repo.refreshSession();
    state = state.copyWith(
      user: refreshed,
      clearUser: refreshed == null,
      isInitializing: false,
      clearError: true,
    );
  }

  Future<void> setPendingInviteCode(String code) async {
    final trimmed = code.trim();
    final prefs = ref.read(sharedPreferencesProvider);
    if (trimmed.isEmpty) {
      await prefs.remove(AppConfig.prefPendingInviteKey);
    } else {
      await prefs.setString(AppConfig.prefPendingInviteKey, trimmed);
    }
    state = state.copyWith(pendingInviteCode: trimmed);
  }

  Future<void> updateServerUrl(String url) async {
    final repo = ref.read(authRepositoryProvider);
    await repo.updateServerUrl(url);
    state = state.copyWith(serverUrl: repo.baseUrl, clearError: true);
  }

  Future<String> testServerHealth() async {
    final repo = ref.read(authRepositoryProvider);
    final res = await repo.checkHealth();
    final service = res['service'] ?? 'renojot-server';
    final version = res['version'] ?? '';
    return '连接正常：$service $version'.trim();
  }

  Future<bool> login({required String email, required String password}) async {
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final user = await ref
          .read(authRepositoryProvider)
          .login(email: email, password: password);
      state = state.copyWith(
        user: user,
        isBusy: false,
        isInitializing: false,
        clearError: true,
      );
      return true;
    } on AppError catch (e) {
      state = state.copyWith(isBusy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(isBusy: false, errorMessage: '登录失败，请稍后重试');
      return false;
    }
  }

  Future<bool> register({
    required String email,
    required String password,
    required String name,
    String inviteCode = '',
  }) async {
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      final user = await ref
          .read(authRepositoryProvider)
          .register(
            email: email,
            password: password,
            name: name,
            inviteCode: inviteCode,
          );
      state = state.copyWith(
        user: user,
        isBusy: false,
        isInitializing: false,
        clearError: true,
      );
      return true;
    } on AppError catch (e) {
      state = state.copyWith(isBusy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(isBusy: false, errorMessage: '注册失败，请稍后重试');
      return false;
    }
  }

  Future<String> requestPasswordReset(String email) {
    return ref.read(opsRepositoryProvider).requestPasswordReset(email);
  }

  Future<void> deleteAccount(String password) async {
    await ref.read(opsRepositoryProvider).deleteAccount(password);
    await logout();
  }

  Future<void> logout() async {
    final uid = state.user?.id ?? '';
    if (uid.isNotEmpty) {
      await ref.read(offlineQueueStoreProvider).clearAllForUser(uid);
    }
    await expireSession();
  }

  // An expired token must never discard unsent work. Only explicit logout clears it.
  Future<void> expireSession() async {
    await ref.read(authRepositoryProvider).logout();
    state = state.copyWith(
      clearUser: true,
      isBusy: false,
      isInitializing: false,
      clearError: true,
    );
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
