import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 应用配置：支持通过 --dart-define=API_BASE_URL=... 或登录页本地覆盖配置服务端地址。
/// 绝不对 Android 移动端硬编码 127.0.0.1 / localhost。
class AppConfig {
  static const String appNameZh = '新家记';
  static const String appNameEn = 'RenoJot';
  static const String slogan = '从一间空房，到一个家。';

  static const String _envApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static const String prefServerUrlKey = 'renojot_server_url';
  static const String prefAuthTokenKey = 'renojot_auth_token';
  static const String prefAuthUserJsonKey = 'renojot_auth_user_json';
  static const String prefThemeModeKey = 'renojot_theme_mode';
  static const String prefPendingInviteKey = 'renojot_pending_invite_code';

  static String lastProjectKeyForUser(String userId) =>
      'renojot_last_project_$userId';

  static String resolveDefaultBaseUrl() {
    final envUrl = _envApiBaseUrl.trim();
    if (envUrl.isNotEmpty) {
      return _normalizeBaseUrl(envUrl);
    }
    if (kIsWeb) {
      final host = Uri.base.host;
      if (host == 'localhost' || host == '127.0.0.1') {
        return 'http://127.0.0.1:8090';
      }
      return _normalizeBaseUrl(Uri.base.origin);
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        // Android 模拟器宿主机回环地址；真机局域网联调请通过 --dart-define 或登录页配置。
        return 'http://10.0.2.2:8090';
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.fuchsia:
        return 'http://127.0.0.1:8090';
    }
  }

  static String loadBaseUrl(SharedPreferences prefs) {
    if (kReleaseMode &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      final url = resolveDefaultBaseUrl();
      final uri = Uri.parse(url);
      if (uri.scheme != 'https' || uri.host.isEmpty) {
        throw StateError('正式版本需要 HTTPS 服务地址');
      }
      return url;
    }
    final saved = prefs.getString(prefServerUrlKey)?.trim() ?? '';
    if (saved.isNotEmpty) {
      return _normalizeBaseUrl(saved);
    }
    return resolveDefaultBaseUrl();
  }

  static Future<void> saveBaseUrl(SharedPreferences prefs, String url) async {
    final normalized = _normalizeBaseUrl(url);
    if (normalized.isEmpty) {
      await prefs.remove(prefServerUrlKey);
    } else {
      await prefs.setString(prefServerUrlKey, normalized);
    }
  }

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}
