import 'package:pocketbase/pocketbase.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';

class AuthRepository {
  AuthRepository(this._holder);

  final PbClientHolder _holder;

  String get baseUrl => _holder.baseUrl;

  bool get hasStoredSession =>
      _holder.client.authStore.isValid &&
      _holder.client.authStore.record != null;

  UserProfile? get currentUser {
    final rec = _holder.client.authStore.record;
    if (rec == null) return null;
    return _recordToProfile(rec);
  }

  Future<void> updateServerUrl(String url) => _holder.updateBaseUrl(url);

  Future<Map<String, dynamic>> checkHealth() async {
    try {
      final res = await _holder.client.send<dynamic>(
        '/api/renovation/v1/health',
        method: 'GET',
      );
      if (res is Map<String, dynamic>) return res;
      if (res is Map) return Map<String, dynamic>.from(res);
      return {'status': 'ok'};
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  Future<UserProfile> login({
    required String email,
    required String password,
  }) async {
    try {
      final auth = await _holder.client
          .collection('users')
          .authWithPassword(email.trim(), password);
      await _holder.persistAuth(auth.token, auth.record);
      return _recordToProfile(auth.record);
    } catch (e) {
      final mapped = mapPocketBaseError(e);
      if (mapped.statusCode == 400) {
        throw const AppError(
          kind: AppErrorKind.validation,
          message: '邮箱或密码不正确',
          statusCode: 400,
        );
      }
      throw mapped;
    }
  }

  Future<UserProfile> register({
    required String email,
    required String password,
    required String name,
    String inviteCode = '',
  }) async {
    final trimmedEmail = email.trim();
    final trimmedName = name.trim();
    try {
      await _holder.client.send<dynamic>(
        '/api/renovation/v1/auth/register',
        method: 'POST',
        body: {
          'email': trimmedEmail,
          'password': password,
          'name': trimmedName,
          if (inviteCode.trim().isNotEmpty) 'inviteCode': inviteCode.trim(),
        },
      );
      return await login(email: trimmedEmail, password: password);
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  /// 刷新并验证当前本地会话有效性。
  Future<UserProfile?> refreshSession() async {
    if (!hasStoredSession) return null;
    try {
      final auth = await _holder.client.collection('users').authRefresh();
      await _holder.persistAuth(auth.token, auth.record);
      return _recordToProfile(auth.record);
    } catch (e) {
      final mapped = mapPocketBaseError(e);
      if (mapped.kind == AppErrorKind.unauthenticated ||
          mapped.statusCode == 401 ||
          mapped.statusCode == 403) {
        await logout();
        return null;
      }
      // 网络离线时保留本地身份以便提示重连
      return currentUser;
    }
  }

  Future<void> logout() async {
    try {
      await _holder.client.realtime.unsubscribe();
    } catch (_) {}
    await _holder.clearAuth();
  }

  UserProfile _recordToProfile(RecordModel rec) {
    return UserProfile(
      id: rec.id,
      email: rec.getStringValue('email'),
      name: rec.getStringValue('name'),
    );
  }
}
