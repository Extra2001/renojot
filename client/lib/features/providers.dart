import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/data/local/offline_queue_store.dart';
import 'package:renojot/data/pocketbase/pb_client_factory.dart';
import 'package:renojot/data/repositories/auth_repository.dart';
import 'package:renojot/data/repositories/finance_repository.dart';
import 'package:renojot/data/repositories/item_repository.dart';
import 'package:renojot/data/repositories/ops_repository.dart';
import 'package:renojot/data/repositories/project_repository.dart';
import 'package:renojot/data/repositories/record_repository.dart';
import 'package:renojot/data/repositories/site_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden');
});

final pbClientHolderProvider = Provider<PbClientHolder>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return PbClientHolder(prefs);
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(pbClientHolderProvider));
});

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  return ProjectRepository(ref.watch(pbClientHolderProvider));
});

final recordRepositoryProvider = Provider<RecordRepository>((ref) {
  return RecordRepository(ref.watch(pbClientHolderProvider));
});

final itemRepositoryProvider = Provider<ItemRepository>((ref) {
  return ItemRepository(ref.watch(pbClientHolderProvider));
});

final financeRepositoryProvider = Provider<FinanceRepository>((ref) {
  return FinanceRepository(ref.watch(pbClientHolderProvider));
});

final siteRepositoryProvider = Provider<SiteRepository>((ref) {
  return SiteRepository(ref.watch(pbClientHolderProvider));
});

final opsRepositoryProvider = Provider<OpsRepository>((ref) {
  return OpsRepository(ref.watch(pbClientHolderProvider));
});

final offlineQueueStoreProvider = Provider<OfflineQueueStore>((ref) {
  return OfflineQueueStore(ref.watch(sharedPreferencesProvider));
});

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getString(AppConfig.prefThemeModeKey) ?? 'system';
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = ref.read(sharedPreferencesProvider);
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await prefs.setString(AppConfig.prefThemeModeKey, value);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);
