import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/auth/confirm_logout.dart';
import 'package:renojot/features/projects/join_invite_dialog.dart';
import 'package:renojot/features/projects/project_controller.dart';

class ProjectOnboardingPage extends ConsumerStatefulWidget {
  const ProjectOnboardingPage({super.key});

  @override
  ConsumerState<ProjectOnboardingPage> createState() =>
      _ProjectOnboardingPageState();
}

class _ProjectOnboardingPageState extends ConsumerState<ProjectOnboardingPage> {
  bool _checkedPendingInvite = false;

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
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final projState = ref.watch(projectControllerProvider);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appNameZh),
        actions: [
          TextButton.icon(
            onPressed: () => confirmLogout(context, ref),
            icon: const Icon(Icons.logout),
            label: const Text('退出'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.home_work_outlined, size: 48, color: cs.primary),
                  const SizedBox(height: 16),
                  Text(
                    '欢迎，${auth.user?.displayName ?? ''}',
                    style: tt.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '还没有加入任何装修项目。新建一个项目，或粘贴家人发来的邀请码加入。',
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                  if (projState.revokedNotice != null) ...[
                    const SizedBox(height: 16),
                    Card.outlined(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          projState.revokedNotice!,
                          style: tt.bodyMedium?.copyWith(color: cs.error),
                        ),
                      ),
                    ),
                  ],
                  if (projState.errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      projState.errorMessage!,
                      style: tt.bodyMedium?.copyWith(color: cs.error),
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: () => ref
                          .read(projectControllerProvider.notifier)
                          .loadProjects(),
                      child: const Text("重新加载项目"),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => showCreateProjectDialog(context, ref),
                    icon: const Icon(Icons.add_home_outlined),
                    label: const Text('创建新家项目'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => showJoinInviteDialog(
                      context,
                      ref,
                      initialCode: auth.pendingInviteCode,
                    ),
                    icon: const Icon(Icons.group_add_outlined),
                    label: const Text('输入邀请码加入'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
