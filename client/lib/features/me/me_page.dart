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

  Future<void> _exportBinary(
    BuildContext context,
    WidgetRef ref, {
    required Future<Uint8List> Function() loader,
    required String filename,
    required String mimeType,
  }) async {
    try {
      final bytes = await loader();
      final msg = await saveExportedFile(
        filename: filename,
        bytes: bytes,
        mimeType: mimeType,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('导出文件失败，请稍后重试')));
      }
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
                Text(
                  '1. 数据归属：你在「新家记」中录入的预算、采购清单、账本流水、合同与现场照片均仅属于对应装修项目，默认仅家庭成员可见。',
                ),
                SizedBox(height: 10),
                Text(
                  '2. 照片保护：所有上传的照片和 PDF 均受成员权限保护，不对外公开链接；成员被移除后，原有访问权限立即失效。',
                ),
                SizedBox(height: 10),
                Text(
                  '3. 外部协作隔离：邀请工长、设计师或访客时，对方仅能查看明确共享的施工与整改内容，无法查看家庭价格、预算、合同与私密笔记。',
                ),
                SizedBox(height: 10),
                Text(
                  '4. 随时带走与删除：家庭成员可随时导出表格（XLSX）或包含全部原图的完整档案包（ZIP）；项目所有者可随时转让或彻底删除项目，本人亦可验证密码后注销账号。',
                ),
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
                        selected: p.id == activeProject?.id,
                        title: Text(p.name),
                        subtitle: Text(p.roleLabel),
                        trailing: p.id == activeProject?.id
                            ? (compact ? null : const Chip(label: Text('当前项目')))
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
                        showSelectedIcon: !compact,
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text('系统'),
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
                Text('数据导出与备份', style: tt.titleMedium),
                const SizedBox(height: 8),
                Card.outlined(
                  child: Column(
                    children: [
                      if (isFamily) ...[
                        ListTile(
                          leading: const Icon(Icons.grid_on_outlined),
                          title: const Text('导出完整项目表格（XLSX）'),
                          subtitle: const Text('包含预算总览、采购清单、账本流水与施工验收'),
                          trailing: const Icon(Icons.download_outlined),
                          onTap: () => _exportBinary(
                            context,
                            ref,
                            loader: () => ref
                                .read(opsRepositoryProvider)
                                .downloadProjectXlsx(activeProject.id),
                            filename: '${activeProject.name}-完整表格.xlsx',
                            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                          ),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.folder_zip_outlined),
                          title: const Text('导出完整项目档案（ZIP，含全部原图）'),
                          subtitle: const Text('含表格、结构化备份清单与所有受保护原始照片附件'),
                          trailing: const Icon(Icons.download_outlined),
                          onTap: () => _exportBinary(
                            context,
                            ref,
                            loader: () => ref
                                .read(opsRepositoryProvider)
                                .downloadProjectArchiveZip(activeProject.id),
                            filename: '${activeProject.name}-完整档案.zip',
                            mimeType: 'application/zip',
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
                        subtitle: const Text('查看当前项目已上传照片和 PDF 占用空间'),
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
                        subtitle: const Text('查看项目导出与所有权变更轨迹'),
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
                          subtitle: const Text('移交给本项目的一位家庭管理员'),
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
                          subtitle: const Text('永久删除本项目所有记录、照片与账本，建议先导出档案'),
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
                      subtitle: const Text('验证登录密码后注销本人账号（名下项目须先转让或删除）'),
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
