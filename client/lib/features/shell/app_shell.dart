import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/projects/join_invite_dialog.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/record_controller.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  bool _checkedPendingInvite = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_checkedPendingInvite) {
      _checkedPendingInvite = true;
      final pending = ref.read(authControllerProvider).pendingInviteCode;
      if (pending.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            showJoinInviteDialog(context, ref, initialCode: pending);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(recordControllerProvider.notifier).reconnectAndSync();
    }
  }

  void _onSelect(int visibleIndex, List<int> branchIndices) {
    final targetBranch = branchIndices[visibleIndex];
    widget.navigationShell.goBranch(
      targetBranch,
      initialLocation: targetBranch == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 确保壳层存活期间实时同步控制器保持活跃
    ref.watch(recordControllerProvider);
    final isFamily =
        ref.watch(
          projectControllerProvider.select(
            (s) => s.activeProject?.isFamilyMember,
          ),
        ) ??
        true;

    // 家庭成员：首页(0) / 物品(1) / 记录(2) / 账本(3) / 我的(4)
    // 外部协作者与访客：仅 首页(0) / 记录(2) / 我的(4)，绝不显示家庭财务与采购入口
    final branchIndices = isFamily ? const [0, 1, 2, 3, 4] : const [0, 2, 4];
    final currentBranch = widget.navigationShell.currentIndex;
    var selectedVisible = branchIndices.indexOf(currentBranch);
    if (selectedVisible < 0) {
      selectedVisible = 0;
    }

    final railDestinations = <NavigationRailDestination>[
      const NavigationRailDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: Text('首页'),
      ),
      if (isFamily)
        const NavigationRailDestination(
          icon: Icon(Icons.shopping_bag_outlined),
          selectedIcon: Icon(Icons.shopping_bag),
          label: Text('物品'),
        ),
      const NavigationRailDestination(
        icon: Icon(Icons.photo_library_outlined),
        selectedIcon: Icon(Icons.photo_library),
        label: Text('记录'),
      ),
      if (isFamily)
        const NavigationRailDestination(
          icon: Icon(Icons.account_balance_wallet_outlined),
          selectedIcon: Icon(Icons.account_balance_wallet),
          label: Text('账本'),
        ),
      const NavigationRailDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: Text('我的'),
      ),
    ];

    final barDestinations = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: '首页',
      ),
      if (isFamily)
        const NavigationDestination(
          icon: Icon(Icons.shopping_bag_outlined),
          selectedIcon: Icon(Icons.shopping_bag),
          label: '物品',
        ),
      const NavigationDestination(
        icon: Icon(Icons.photo_library_outlined),
        selectedIcon: Icon(Icons.photo_library),
        label: '记录',
      ),
      if (isFamily)
        const NavigationDestination(
          icon: Icon(Icons.account_balance_wallet_outlined),
          selectedIcon: Icon(Icons.account_balance_wallet),
          label: '账本',
        ),
      const NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: '我的',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 640;
        final isExtendedRail = constraints.maxWidth >= 1100;

        if (isWide) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: selectedVisible,
                  onDestinationSelected: (i) => _onSelect(i, branchIndices),
                  extended: isExtendedRail,
                  labelType: isExtendedRail
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  destinations: railDestinations,
                ),
                const VerticalDivider(width: 1),
                Expanded(child: widget.navigationShell),
              ],
            ),
          );
        }

        return Scaffold(
          body: widget.navigationShell,
          bottomNavigationBar: NavigationBar(
            selectedIndex: selectedVisible,
            onDestinationSelected: (i) => _onSelect(i, branchIndices),
            destinations: barDestinations,
          ),
        );
      },
    );
  }
}
