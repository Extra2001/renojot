import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/auth/auth_page.dart';
import 'package:renojot/features/finance/finance_page.dart';
import 'package:renojot/features/home/home_page.dart';
import 'package:renojot/features/items/items_page.dart';
import 'package:renojot/features/me/me_page.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/projects/project_onboarding_page.dart';
import 'package:renojot/features/providers.dart';
import 'package:renojot/features/shell/app_shell.dart';
import 'package:renojot/features/site/site_page.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

final _routerRefreshProvider = Provider<_RouterRefreshNotifier>((ref) {
  final notifier = _RouterRefreshNotifier();
  ref.listen<AuthState>(authControllerProvider, (_, _) => notifier.trigger());
  ref.listen<ProjectState>(
    projectControllerProvider,
    (_, _) => notifier.trigger(),
  );
  ref.onDispose(notifier.dispose);
  return notifier;
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = ref.watch(_routerRefreshProvider);
  return GoRouter(
    initialLocation: '/home',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final proj = ref.read(projectControllerProvider);
      final loc = state.matchedLocation;

      if (auth.isInitializing) {
        return loc == '/loading' ? null : '/loading';
      }
      if (!auth.isAuthenticated) {
        return loc == '/auth' ? null : '/auth';
      }
      if (proj.isLoading && proj.projects.isEmpty) {
        return loc == '/loading' ? null : '/loading';
      }
      if (proj.projects.isEmpty) {
        return loc == '/onboarding' ? null : '/onboarding';
      }
      if (loc == '/auth' || loc == '/onboarding' || loc == '/loading') {
        return '/home';
      }
      if (loc == '/records') {
        return '/home';
      }
      final active = proj.activeProject;
      if (active != null &&
          !active.isFamilyMember &&
          (loc == '/items' || loc == '/finance')) {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/loading',
        builder: (_, _) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(path: '/auth', builder: (_, _) => const AuthPage()),
      GoRoute(
        path: '/onboarding',
        builder: (_, _) => const ProjectOnboardingPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/home', builder: (_, _) => const HomePage()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/items', builder: (_, _) => const ItemsPage()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/site',
                builder: (_, state) {
                  final tab =
                      int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0;
                  return SitePage(initialTab: tab, isTabRoot: true);
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/finance', builder: (_, _) => const FinancePage()),
            ],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/me', builder: (_, _) => const MePage())],
          ),
        ],
      ),
    ],
  );
});

class RenoJotApp extends ConsumerWidget {
  const RenoJotApp({super.key});

  static const _seedColor = Color(0xFF2E6B5E);

  /// 优先匹配各平台标准简体中文字体，避免系统语言为英文（如 en-CN）时回退到日/繁字形。
  static const _scFontFallback = <String>[
    'PingFang SC',
    'Hiragino Sans GB',
    'Microsoft YaHei',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
    'Noto Sans SC',
  ];

  static ThemeData _buildTheme(Brightness brightness) {
    final cs = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamilyFallback: _scFontFallback,
      colorScheme: cs,
      // 保留 MD3 官方默认形状与配色，仅统一 Outlined 输入框样式
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: '${AppConfig.appNameZh} · ${AppConfig.appNameEn}',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      locale: const Locale.fromSubtags(
        languageCode: 'zh',
        scriptCode: 'Hans',
        countryCode: 'CN',
      ),
      supportedLocales: const [
        Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hans',
          countryCode: 'CN',
        ),
        Locale('zh', 'CN'),
        Locale('zh'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    );
  }
}
