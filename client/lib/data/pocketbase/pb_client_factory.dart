import 'dart:convert';

import 'package:pocketbase/pocketbase.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/data/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 封装 PocketBase Dart SDK 实例与受保护文件短时令牌管理。
/// PocketBase SDK 仅允许出现在 data 层，UI 与状态层禁止直接依赖。
class PbClientHolder {
  PbClientHolder(this._prefs)
    : _baseUrl = AppConfig.loadBaseUrl(_prefs),
      _pb = PocketBase(AppConfig.loadBaseUrl(_prefs)) {
    _restoreAuthFromPrefs();
  }

  final SharedPreferences _prefs;
  String _baseUrl;
  PocketBase _pb;

  String? _cachedFileToken;
  DateTime? _cachedFileTokenAt;

  String get baseUrl => _baseUrl;
  PocketBase get client => _pb;

  void _restoreAuthFromPrefs() {
    final token = _prefs.getString(AppConfig.prefAuthTokenKey) ?? '';
    final rawUser = _prefs.getString(AppConfig.prefAuthUserJsonKey) ?? '';
    if (token.isEmpty || rawUser.isEmpty) {
      return;
    }
    try {
      final decoded = jsonDecode(rawUser);
      if (decoded is Map<String, dynamic>) {
        _pb.authStore.save(token, RecordModel.fromJson(decoded));
      }
    } catch (_) {
      _pb.authStore.clear();
    }
  }

  Future<void> persistAuth(String token, RecordModel record) async {
    _pb.authStore.save(token, record);
    await _prefs.setString(AppConfig.prefAuthTokenKey, token);
    await _prefs.setString(
      AppConfig.prefAuthUserJsonKey,
      jsonEncode(record.toJson()),
    );
    clearFileTokenCache();
  }

  Future<void> clearAuth() async {
    _pb.authStore.clear();
    clearFileTokenCache();
    await _prefs.remove(AppConfig.prefAuthTokenKey);
    await _prefs.remove(AppConfig.prefAuthUserJsonKey);
  }

  Future<void> updateBaseUrl(String newUrl) async {
    await AppConfig.saveBaseUrl(_prefs, newUrl);
    final resolved = AppConfig.loadBaseUrl(_prefs);
    if (resolved == _baseUrl) return;
    _baseUrl = resolved;
    _pb = PocketBase(_baseUrl);
    _restoreAuthFromPrefs();
    clearFileTokenCache();
  }

  void clearFileTokenCache() {
    _cachedFileToken = null;
    _cachedFileTokenAt = null;
  }

  /// 获取或刷新受保护附件短时文件访问令牌（缓存不超过 90 秒）。
  Future<String> getFileToken({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedFileToken != null &&
        _cachedFileTokenAt != null &&
        now.difference(_cachedFileTokenAt!) < const Duration(seconds: 90)) {
      return _cachedFileToken!;
    }
    try {
      final token = await _pb.files.getToken();
      _cachedFileToken = token;
      _cachedFileTokenAt = now;
      return token;
    } catch (e) {
      throw mapPocketBaseError(e);
    }
  }

  /// 构造受保护附件 URL（支持原图或缩略图 thumb，如 320x320）。
  String buildProtectedFileUrl(
    RecordAttachment attachment,
    String fileToken, {
    String? thumb,
  }) {
    final query = <String, String>{'token': fileToken};
    if (thumb != null && thumb.isNotEmpty) {
      query['thumb'] = thumb;
    }
    final uri = Uri.parse(
      '$_baseUrl/api/files/${attachment.collectionId}/${attachment.id}/${Uri.encodeComponent(attachment.fileName)}',
    ).replace(queryParameters: query);
    return uri.toString();
  }
}

AppError mapPocketBaseError(Object error) {
  if (error is AppError) return error;
  if (error is ClientException) {
    final status = error.statusCode;
    final resp = error.response;
    final code = resp['code']?.toString();
    final msg = _extractMessage(resp);

    if (status == 0) {
      return const AppError(
        kind: AppErrorKind.network,
        message: '当前网络不太稳定，请稍后重试',
        statusCode: 0,
      );
    }
    if (status == 401) {
      return AppError(
        kind: AppErrorKind.unauthenticated,
        message: msg.isNotEmpty ? msg : '未登录或登录已过期，请重新登录',
        code: code,
        statusCode: status,
      );
    }
    if (status == 403 || status == 404) {
      return AppError(
        kind: AppErrorKind.forbiddenOrNotFound,
        message: msg.isNotEmpty ? msg : '无权访问或内容不存在',
        code: code,
        statusCode: status,
      );
    }
    if (status == 409) {
      SiteRecord? latest;
      Map<String, dynamic>? latestMap;
      final rawLatest = resp['latest'];
      if (rawLatest is Map<String, dynamic>) {
        latestMap = rawLatest;
        if (rawLatest.containsKey('authorName')) {
          latest = SiteRecord.fromJson(rawLatest);
        }
      } else if (rawLatest is Map) {
        latestMap = Map<String, dynamic>.from(rawLatest);
        if (latestMap.containsKey('authorName')) {
          latest = SiteRecord.fromJson(latestMap);
        }
      }
      return AppError(
        kind: AppErrorKind.conflict,
        message: msg.isNotEmpty ? msg : '内容刚被其他成员更新，请确认后再保存',
        code: code,
        statusCode: status,
        latestRecord: latest,
        latestPayload: latestMap,
      );
    }
    if (status == 413) {
      return AppError(
        kind: AppErrorKind.payloadTooLarge,
        message: msg.isNotEmpty ? msg : '单个附件超过大小上限（20 MB）',
        code: code,
        statusCode: status,
      );
    }
    if (status == 400 || status == 415 || status == 422) {
      return AppError(
        kind: AppErrorKind.validation,
        message: msg.isNotEmpty ? msg : '请检查输入内容或文件格式',
        code: code,
        statusCode: status,
      );
    }
    return AppError(
      kind: AppErrorKind.unknown,
      message: msg.isNotEmpty ? msg : '操作暂时失败，请稍后重试',
      code: code,
      statusCode: status,
    );
  }
  return const AppError(kind: AppErrorKind.network, message: '网络请求异常，请稍后重试');
}

String _extractMessage(Map<String, dynamic> resp) {
  final direct = resp['message']?.toString().trim() ?? '';
  if (direct.isNotEmpty && direct != 'Failed to create record.') {
    return direct;
  }
  final data = resp['data'];
  if (data is Map) {
    for (final entry in data.entries) {
      final val = entry.value;
      if (val is Map && val['message'] != null) {
        final fieldMsg = val['message'].toString().trim();
        if (fieldMsg.isNotEmpty) {
          return '${entry.key}: $fieldMsg';
        }
      }
    }
  }
  return direct;
}
