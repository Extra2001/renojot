import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/join_invite_dialog.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';

class MePage extends ConsumerWidget {
  const MePage({super.key});

  Future<void> _createInvitation(BuildContext context, WidgetRef ref) async {
    try {
      final inv = await ref
          .read(projectControllerProvider.notifier)
          .createInvitation();
      final code = inv.code ?? '';
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('已生成邀请码（家庭管理员）'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('请将此邀请码发给家人。单次有效，24 小时后自动过期，可随时撤销：'),
                const SizedBox(height: 12),
                SelectableText(
                  code,
                  style: Theme.of(ctx).textTheme.headlineSmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(const SnackBar(content: Text('邀请码已复制')));
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('复制'),
            ),
          ],
        ),
      );
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _confirmRemoveMember(
    BuildContext context,
    WidgetRef ref,
    ProjectMember member,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除项目成员'),
        content: Text('确定移除「${member.name}」吗？移除后，对方将无法再查看或编辑本项目的记录与照片。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref
          .read(projectControllerProvider.notifier)
          .removeMember(member.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已移除 ${member.name}')));
      }
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final projState = ref.watch(projectControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final activeProject = projState.activeProject;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // 账号信息
              Card.outlined(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(auth.user?.displayName ?? ''),
                  subtitle: Text(auth.user?.email ?? ''),
                  trailing: OutlinedButton(
                    onPressed: () async {
                      await ref.read(recordRepositoryProvider).unsubscribeAll();
                      await ref.read(authControllerProvider.notifier).logout();
                    },
                    child: const Text('退出登录'),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // 项目切换与管理
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('我的项目', style: tt.titleMedium),
                  TextButton.icon(
                    onPressed: () => showJoinInviteDialog(context, ref),
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('输入邀请码'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => showCreateProjectDialog(context, ref),
                    icon: const Icon(Icons.add),
                    label: const Text('新建项目'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Card.outlined(
                child: Column(
                  children: [
                    for (final p in projState.projects)
                      ListTile(
                        leading: Icon(
                          p.id == activeProject?.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: p.id == activeProject?.id ? cs.primary : null,
                        ),
                        title: Text(p.name),
                        subtitle: Text('角色：${p.roleLabel}'),
                        trailing: p.id == activeProject?.id
                            ? const Chip(label: Text('当前项目'))
                            : TextButton(
                                onPressed: () => ref
                                    .read(projectControllerProvider.notifier)
                                    .selectProject(p.id),
                                child: const Text('切换'),
                              ),
                      ),
                  ],
                ),
              ),

              if (activeProject != null) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('项目成员（${activeProject.name}）', style: tt.titleMedium),
                    if (activeProject.isOwner)
                      FilledButton.tonalIcon(
                        onPressed: () => _createInvitation(context, ref),
                        icon: const Icon(Icons.person_add_outlined),
                        label: const Text('生成邀请码'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Card.outlined(
                  child: Column(
                    children: [
                      for (final m in projState.members)
                        ListTile(
                          leading: Icon(
                            m.isOwner
                                ? Icons.verified_user_outlined
                                : Icons.group_outlined,
                          ),
                          title: Text(m.isSelf ? '${m.name}（我）' : m.name),
                          subtitle: Text(m.roleLabel),
                          trailing: activeProject.isOwner && !m.isOwner
                              ? TextButton(
                                  onPressed: () =>
                                      _confirmRemoveMember(context, ref, m),
                                  child: Text(
                                    '移除',
                                    style: TextStyle(color: cs.error),
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
              ],

              // 仅所有者可见邀请历史与撤销入口
              if (activeProject != null &&
                  activeProject.isOwner &&
                  projState.invitations.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('最近邀请记录', style: tt.titleMedium),
                const SizedBox(height: 8),
                Card.outlined(
                  child: Column(
                    children: [
                      for (final inv in projState.invitations)
                        ListTile(
                          leading: const Icon(Icons.mail_outline),
                          title: Text(
                            '尾号 ****-${inv.codeHint} · ${inv.roleLabel}',
                          ),
                          subtitle: Text(
                            '状态：${inv.statusLabel} · 截止 ${formatLocalDateTime(inv.expiresAt)}',
                          ),
                          trailing: inv.isActive
                              ? TextButton(
                                  onPressed: () async {
                                    try {
                                      await ref
                                          .read(
                                            projectControllerProvider.notifier,
                                          )
                                          .revokeInvitation(inv.id);
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              const SnackBar(
                                                content: Text('已撤销该邀请码'),
                                              ),
                                            );
                                      }
                                    } on AppError catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(content: Text(e.message)),
                                        );
                                      }
                                    }
                                  },
                                  child: Text(
                                    '撤销',
                                    style: TextStyle(color: cs.error),
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 20),
              Text('外观设置', style: tt.titleMedium),
              const SizedBox(height: 8),
              Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('主题外观', style: tt.labelLarge),
                      const SizedBox(height: 8),
                      SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text('跟随系统'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text('浅色'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text('深色'),
                          ),
                        ],
                        selected: {themeMode},
                        onSelectionChanged: (v) => ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(v.first),
                      ),
                    ],
                  ),
                ),
              ),
              if (activeProject != null) ...[
                const SizedBox(height: 20),
                Text('数据导出', style: tt.titleMedium),
                const SizedBox(height: 8),
                Card.outlined(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.table_chart_outlined),
                        title: const Text('导出采购清单（CSV）'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          try {
                            final csv = await ref
                                .read(itemControllerProvider.notifier)
                                .exportCsv();
                            await Clipboard.setData(ClipboardData(text: csv));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已复制采购清单 CSV')),
                              );
                            }
                          } on AppError catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(e.message)),
                              );
                            }
                          }
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: const Text('导出账本流水（CSV）'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          try {
                            final csv = await ref
                                .read(financeControllerProvider.notifier)
                                .exportCsv();
                            await Clipboard.setData(ClipboardData(text: csv));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已复制账本流水 CSV')),
                              );
                            }
                          } on AppError catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(e.message)),
                              );
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
