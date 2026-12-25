import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/export/file_downloader.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/data/repositories/ops_repository.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/auth/confirm_logout.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/join_invite_dialog.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:renojot/features/site/site_controller.dart';

part 'storage_dialogs.dart';
part 'export_dialog.dart';
part 'project_dialogs.dart';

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
        content: Text('移除「${member.name}」后，对方将无法再查看或编辑本项目。'),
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

  Future<void> _exportBinary(
    BuildContext context,
    WidgetRef ref,
    ProjectSummary project,
    ProjectExportType type,
  ) async {
    final job = ref.read(opsRepositoryProvider).projectExport(project.id, type);
    final msg = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ExportDialog(job: job, filename: '${project.name}-${type.suffix}'),
    );
    if (context.mounted && msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _showPrivacyDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('隐私与数据说明'),
        content: const SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('1. 归属：预算、清单、账本和照片仅本项目家人可见。'),
                SizedBox(height: 10),
                Text('2. 照片：照片与 PDF 仅成员可访问，移除成员后立即失效。'),
                SizedBox(height: 10),
                Text('3. 协作：外部成员仅见共享施工，不见价格与合同。'),
                SizedBox(height: 10),
                Text('4. 导出与删除：家人可导出表格或含原图档案；所有者可转让、删除项目，账号可验密注销。'),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('我知道了'),
          ),
        ],
      ),
    );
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
    final compact =
        MediaQuery.sizeOf(context).width < 480 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final cardRowHeight =
        72 + Theme.of(context).visualDensity.baseSizeAdjustment.dy;
    final themeLabel = switch (themeMode) {
      ThemeMode.light => '浅色',
      ThemeMode.dark => '深色',
      ThemeMode.system => '系统',
    };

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
                  leading: compact
                      ? null
                      : const CircleAvatar(child: Icon(Icons.person_outline)),
                  title: Text(auth.user?.displayName ?? ''),
                  subtitle: Text(auth.user?.email ?? ''),
                  trailing: compact
                      ? IconButton(
                          tooltip: '退出登录',
                          onPressed: () => confirmLogout(context, ref),
                          icon: const Icon(Icons.logout),
                        )
                      : OutlinedButton(
                          onPressed: () => confirmLogout(context, ref),
                          child: const Text('退出登录'),
                        ),
                ),
              ),
              const SizedBox(height: 20),

              // 项目切换与管理
              Row(
                children: [
                  Expanded(child: Text('我的项目', style: tt.titleMedium)),
                  IconButton(
                    tooltip: '输入邀请码',
                    onPressed: () => showJoinInviteDialog(context, ref),
                    icon: const Icon(Icons.key_outlined),
                  ),
                  IconButton.filledTonal(
                    tooltip: '新建项目',
                    onPressed: () => showCreateProjectDialog(context, ref),
                    icon: const Icon(Icons.add),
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
                        selected: p.id == activeProject?.id,
                        title: Text(p.name),
                        subtitle: Text(p.roleLabel),
                        onTap: p.id == activeProject?.id
                            ? null
                            : () => ref
                                  .read(projectControllerProvider.notifier)
                                  .selectProject(p.id),
                        trailing: p.isOwner
                            ? IconButton(
                                tooltip: '重命名项目',
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) =>
                                      _RenameProjectDialog(project: p),
                                ),
                                icon: const Icon(Icons.edit_outlined),
                              )
                            : null,
                      ),
                  ],
                ),
              ),

              if (activeProject != null) ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '项目成员（${activeProject.name}）',
                        style: tt.titleMedium,
                      ),
                    ),
                    if (activeProject.canManageExternalMembers)
                      IconButton.filledTonal(
                        tooltip: '邀请成员',
                        onPressed: () => _openCreateInvitationDialog(
                          context,
                          ref,
                          activeProject,
                        ),
                        icon: const Icon(Icons.person_add_alt_1_outlined),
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
                              ? IconButton(
                                  tooltip: '移除成员',
                                  onPressed: () =>
                                      _confirmRemoveMember(context, ref, m),
                                  icon: Icon(
                                    Icons.person_remove_outlined,
                                    color: cs.error,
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
                              ? IconButton(
                                  tooltip: '撤销邀请码',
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
                                  icon: Icon(Icons.link_off, color: cs.error),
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
                child: ListTile(
                  minTileHeight: cardRowHeight,
                  leading: const Icon(Icons.brightness_6_outlined),
                  title: const Text('主题外观'),
                  trailing: PopupMenuButton<ThemeMode>(
                    tooltip: '选择主题',
                    initialValue: themeMode,
                    onSelected: (mode) =>
                        ref.read(themeModeProvider.notifier).setThemeMode(mode),
                    itemBuilder: (_) => [
                      for (final (mode, label) in [
                        (ThemeMode.system, '系统'),
                        (ThemeMode.light, '浅色'),
                        (ThemeMode.dark, '深色'),
                      ])
                        PopupMenuItem(
                          value: mode,
                          height: 48,
                          child: Row(
                            children: [
                              SizedBox(
                                width: 18,
                                child: themeMode == mode
                                    ? Icon(
                                        Icons.done,
                                        size: 18,
                                        color: cs.primary,
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 12),
                              Text(label),
                            ],
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(themeLabel),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              if (activeProject != null) ...[
                const SizedBox(height: 20),
                Text('数据导出与备份', style: tt.titleMedium),
                const SizedBox(height: 8),
                Card.outlined(
                  child: Column(
                    children: [
                      if (isFamily) ...[
                        ListTile(
                          leading: const Icon(Icons.grid_on_outlined),
                          title: const Text('导出完整项目表格（XLSX）'),
                          subtitle: const Text('含预算、清单、账本与施工验收'),
                          trailing: const Icon(Icons.download_outlined),
                          onTap: () => _exportBinary(
                            context,
                            ref,
                            activeProject,
                            ProjectExportType.workbook,
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.folder_zip_outlined),
                          title: const Text('导出完整项目档案（ZIP，含全部原图）'),
                          subtitle: const Text('含表格、备份清单与全部原图'),
                          trailing: const Icon(Icons.download_outlined),
                          onTap: () => _exportBinary(
                            context,
                            ref,
                            activeProject,
                            ProjectExportType.archive,
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.table_chart_outlined),
                          title: const Text('复制采购清单（CSV）'),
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
                          title: const Text('复制账本流水（CSV）'),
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
                        title: const Text('复制阶段施工报告（CSV）'),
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

              // 家庭成员可见项目空间与管理
              if (activeProject != null && isFamily) ...[
                const SizedBox(height: 20),
                Text('项目空间与管理', style: tt.titleMedium),
                const SizedBox(height: 8),
                Card.outlined(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.storage_outlined),
                        title: const Text('附件存储容量'),
                        subtitle: const Text('查看照片和 PDF 占用空间'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => _QuotaDialog(
                            projectId: activeProject.id,
                            projectName: activeProject.name,
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.history_outlined),
                        title: const Text('关键操作记录'),
                        subtitle: const Text('查看导出与所有权变更记录'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) =>
                              _AuditLogsDialog(projectId: activeProject.id),
                        ),
                      ),
                      if (activeProject.isOwner) ...[
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.swap_horiz),
                          title: const Text('转让项目所有权'),
                          subtitle: const Text('移交给家庭管理员'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (_) => _TransferOwnershipDialog(
                              project: activeProject,
                              familyAdmins: projState.members
                                  .where((m) => m.role == 'family_admin')
                                  .toList(growable: false),
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: Icon(
                            Icons.delete_forever_outlined,
                            color: cs.error,
                          ),
                          title: Text(
                            '删除当前项目',
                            style: TextStyle(color: cs.error),
                          ),
                          subtitle: const Text('永久删除全部数据，建议先导出档案'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (_) =>
                                _DeleteProjectDialog(project: activeProject),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 20),
              Text('隐私与账号安全', style: tt.titleMedium),
              const SizedBox(height: 8),
              Card.outlined(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('隐私与数据说明'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showPrivacyDialog(context),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.person_remove_outlined,
                        color: cs.error,
                      ),
                      title: Text('注销账号', style: TextStyle(color: cs.error)),
                      subtitle: const Text('注销后无法登录，名下项目须先转让或删除'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => const _DeleteAccountDialog(),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
