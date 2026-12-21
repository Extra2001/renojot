import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/join_invite_dialog.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:renojot/features/site/site_controller.dart';

class MePage extends ConsumerWidget {
  const MePage({super.key});

  Future<void> _openCreateInvitationDialog(
    BuildContext context,
    WidgetRef ref,
    ProjectSummary activeProject,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _CreateInvitationDialog(isOwner: activeProject.isOwner),
    );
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

  bool _canRemove(ProjectSummary activeProject, ProjectMember member) {
    if (member.isOwner || member.isSelf) return false;
    if (activeProject.isOwner) return true;
    if (activeProject.isFamilyMember) {
      return !member.isFamilyMember;
    }
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final projState = ref.watch(projectControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final activeProject = projState.activeProject;
    final isFamily = activeProject?.isFamilyMember ?? false;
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
                    if (activeProject.canManageExternalMembers)
                      FilledButton.tonalIcon(
                        onPressed: () => _openCreateInvitationDialog(
                          context,
                          ref,
                          activeProject,
                        ),
                        icon: const Icon(Icons.person_add_outlined),
                        label: const Text('邀请成员'),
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
                                : (m.isFamilyMember
                                      ? Icons.group_outlined
                                      : (m.isCollaborator
                                            ? Icons.engineering_outlined
                                            : Icons.visibility_outlined)),
                          ),
                          title: Text(m.isSelf ? '${m.name}（我）' : m.name),
                          subtitle: Text(m.roleLabel),
                          trailing: _canRemove(activeProject, m)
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

              // 家庭成员可见邀请历史与撤销入口
              if (activeProject != null &&
                  activeProject.canManageExternalMembers &&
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
                          trailing:
                              inv.isActive &&
                                  (activeProject.isOwner ||
                                      inv.role != 'family_admin')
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
                      if (isFamily) ...[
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
                        const Divider(height: 1),
                      ],
                      ListTile(
                        leading: const Icon(Icons.fact_check_outlined),
                        title: const Text('导出阶段施工报告（CSV）'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          try {
                            final csv = await ref
                                .read(siteControllerProvider.notifier)
                                .exportStageReportCsv();
                            await Clipboard.setData(ClipboardData(text: csv));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已复制阶段施工报告 CSV')),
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

class _CreateInvitationDialog extends ConsumerStatefulWidget {
  const _CreateInvitationDialog({required this.isOwner});
  final bool isOwner;

  @override
  ConsumerState<_CreateInvitationDialog> createState() =>
      _CreateInvitationDialogState();
}

class _CreateInvitationDialogState
    extends ConsumerState<_CreateInvitationDialog> {
  late String _role;
  bool _loading = false;
  String? _generatedCode;
  String? _error;

  @override
  void initState() {
    super.initState();
    _role = widget.isOwner ? 'family_admin' : 'collaborator';
  }

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inv = await ref
          .read(projectControllerProvider.notifier)
          .createInvitation(role: _role);
      if (mounted) {
        setState(() => _generatedCode = inv.code ?? '');
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    if (_generatedCode != null) {
      return AlertDialog(
        title: Text('已生成邀请码（${roleDisplayName(_role)}）'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('单次有效，24 小时后自动过期，可随时撤销：'),
              const SizedBox(height: 12),
              SelectableText(_generatedCode!, style: tt.headlineSmall),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _generatedCode!));
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('邀请码已复制')));
              }
            },
            icon: const Icon(Icons.copy),
            label: const Text('复制'),
          ),
        ],
      );
    }

    return AlertDialog(
      title: const Text('邀请成员加入项目'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(
                  labelText: '成员角色',
                  border: OutlineInputBorder(),
                ),
                items: [
                  if (widget.isOwner)
                    const DropdownMenuItem(
                      value: 'family_admin',
                      child: Text('家庭管理员（可管预算、采购、验收与外部成员）'),
                    ),
                  const DropdownMenuItem(
                    value: 'collaborator',
                    child: Text('外部协作者（工长/设计师，仅见共享施工与整改，不见家庭价格）'),
                  ),
                  const DropdownMenuItem(
                    value: 'guest',
                    child: Text('访客（仅只读查看共享进度与记录）'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _role = v);
                },
              ),
              const SizedBox(height: 10),
              Text(
                '预算、账本、合同和家庭私密记录默认仅对家庭成员可见，邀请外部协作者或访客不会泄露任何价格信息。',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: tt.bodySmall?.copyWith(color: cs.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _loading ? null : _generate,
          child: Text(_loading ? '生成中...' : '生成邀请码'),
        ),
      ],
    );
  }
}
