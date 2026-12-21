import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/export/file_downloader.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/data/repositories/ops_repository.dart';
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

class _QuotaDialog extends ConsumerStatefulWidget {
  const _QuotaDialog({required this.projectId, required this.projectName});
  final String projectId;
  final String projectName;

  @override
  ConsumerState<_QuotaDialog> createState() => _QuotaDialogState();
}

class _QuotaDialogState extends ConsumerState<_QuotaDialog> {
  ProjectQuota? _quota;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final q = await ref
          .read(opsRepositoryProvider)
          .getProjectQuota(widget.projectId);
      if (mounted) setState(() => _quota = q);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('附件存储容量 · ${widget.projectName}'),
      content: SizedBox(
        width: 380,
        child: _error != null
            ? Text(_error!)
            : _quota == null
            ? const SizedBox(
                height: 64,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(value: _quota!.ratio),
                  const SizedBox(height: 12),
                  Text(
                    '已使用：${_formatBytes(_quota!.usedBytes)} / ${_formatBytes(_quota!.limitBytes)}',
                  ),
                  const SizedBox(height: 4),
                  Text('当前共有 ${_quota!.fileCount} 个受保护附件文件'),
                ],
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _AuditLogsDialog extends ConsumerStatefulWidget {
  const _AuditLogsDialog({required this.projectId});
  final String projectId;

  @override
  ConsumerState<_AuditLogsDialog> createState() => _AuditLogsDialogState();
}

class _AuditLogsDialogState extends ConsumerState<_AuditLogsDialog> {
  List<AuditLogEntry>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await ref
          .read(opsRepositoryProvider)
          .listAuditLogs(widget.projectId);
      if (mounted) setState(() => _items = list);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('关键操作记录'),
      content: SizedBox(
        width: 460,
        height: 360,
        child: _error != null
            ? Center(child: Text(_error!))
            : _items == null
            ? const Center(child: CircularProgressIndicator())
            : _items!.isEmpty
            ? const Center(child: Text('暂无关键操作记录'))
            : ListView.separated(
                itemCount: _items!.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final log = _items![i];
                  return ListTile(
                    dense: true,
                    title: Text('${log.actorName} · ${log.actionLabel}'),
                    subtitle: Text(
                      '${log.detail}\n${formatLocalDateTime(log.created)}',
                    ),
                    isThreeLine: true,
                  );
                },
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _TransferOwnershipDialog extends ConsumerStatefulWidget {
  const _TransferOwnershipDialog({
    required this.project,
    required this.familyAdmins,
  });

  final ProjectSummary project;
  final List<ProjectMember> familyAdmins;

  @override
  ConsumerState<_TransferOwnershipDialog> createState() =>
      _TransferOwnershipDialogState();
}

class _TransferOwnershipDialogState
    extends ConsumerState<_TransferOwnershipDialog> {
  String _selectedMemberId = '';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.familyAdmins.isNotEmpty) {
      _selectedMemberId = widget.familyAdmins.first.id;
    }
  }

  Future<void> _submit() async {
    if (_selectedMemberId.isEmpty) {
      setState(() => _error = '请先邀请至少一位家庭管理员加入项目');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(opsRepositoryProvider)
          .transferOwnership(
            projectId: widget.project.id,
            targetMemberId: _selectedMemberId,
          );
      await ref
          .read(projectControllerProvider.notifier)
          .loadProjects(preferProjectId: widget.project.id);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('项目所有权已转让')));
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('转让项目 · ${widget.project.name}'),
      content: SizedBox(
        width: 420,
        child: widget.familyAdmins.isEmpty
            ? const Text('当前项目还没有其他家庭管理员，请先邀请家人作为「家庭管理员」加入后再转让。')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('转让后，对方将成为新的项目所有者，你的角色将调整为家庭管理员。'),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedMemberId,
                    decoration: const InputDecoration(
                      labelText: '接收所有权的家庭管理员',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final m in widget.familyAdmins)
                        DropdownMenuItem(value: m.id, child: Text(m.name)),
                    ],
                    onChanged: (v) =>
                        setState(() => _selectedMemberId = v ?? ''),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (widget.familyAdmins.isNotEmpty)
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? '处理中...' : '确认转让'),
          ),
      ],
    );
  }
}

class _DeleteProjectDialog extends ConsumerStatefulWidget {
  const _DeleteProjectDialog({required this.project});
  final ProjectSummary project;

  @override
  ConsumerState<_DeleteProjectDialog> createState() =>
      _DeleteProjectDialogState();
}

class _DeleteProjectDialogState extends ConsumerState<_DeleteProjectDialog> {
  final _confirmCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_confirmCtrl.text.trim() != widget.project.name.trim()) {
      setState(() => _error = '请输入完整的项目名称「${widget.project.name}」以确认');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final dialogRoute = ModalRoute.of(context);
    try {
      await ref
          .read(opsRepositoryProvider)
          .deleteProject(
            projectId: widget.project.id,
            confirmName: _confirmCtrl.text.trim(),
          );
      await ref.read(projectControllerProvider.notifier).loadProjects();
      if (mounted &&
          (dialogRoute?.isActive ?? false) &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('永久删除项目'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '此操作将永久删除「${widget.project.name}」的全部记录、照片附件、采购清单与账本，无法恢复。建议先导出完整项目档案。',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmCtrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '请输入项目名称确认',
                hintText: widget.project.name,
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? '删除中...' : '永久删除'),
        ),
      ],
    );
  }
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _pwdCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_pwdCtrl.text.isEmpty) {
      setState(() => _error = '请输入当前登录密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final dialogRoute = ModalRoute.of(context);
    try {
      await ref
          .read(authControllerProvider.notifier)
          .deleteAccount(_pwdCtrl.text);
      if (mounted &&
          (dialogRoute?.isActive ?? false) &&
          Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('注销当前账号'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('注销后，你的个人账号与本机缓存将被清除，且无法再登录。如果你仍是某项目的所有者，请先转让或删除该项目。'),
            const SizedBox(height: 12),
            TextField(
              controller: _pwdCtrl,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '当前登录密码',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? '处理中...' : '确认注销'),
        ),
      ],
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
