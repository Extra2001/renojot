import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/features/finance/add_transaction_dialog.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/items_page.dart';
import 'package:renojot/features/projects/join_invite_dialog.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/compose_record_page.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/records/record_detail_view.dart';
import 'package:renojot/features/records/records_page.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:renojot/features/site/site_page.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  Future<void> _quickCreateInvite(
    BuildContext context,
    WidgetRef ref, {
    required String role,
    required String roleLabel,
  }) async {
    try {
      final inv = await ref
          .read(projectControllerProvider.notifier)
          .createInvitation(role: role);
      final code = inv.code ?? '';
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('$roleLabel邀请码'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('该邀请码 24 小时内有效、单次使用，仅在此刻显示一次：'),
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
                      .showSnackBar(const SnackBar(content: Text('已复制邀请码')));
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('复制邀请码'),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projState = ref.watch(projectControllerProvider);
    final recState = ref.watch(recordControllerProvider);
    final finState = ref.watch(financeControllerProvider);
    final siteState = ref.watch(siteControllerProvider);
    final activeProject = projState.activeProject;
    final isFamily = activeProject?.isFamilyMember ?? false;
    final canWrite = activeProject?.canWriteRecords ?? false;
    final budget = finState.budget;
    final hasBudgetData =
        isFamily &&
        (budget.budgetCapCents != null ||
            budget.netPaidCents > 0 ||
            budget.remainingReserveCents > 0);
    final topTasks = siteState.topFourOpenTasks;
    final recentRecords = recState.records.take(4).toList(growable: false);
    final pending = recState.currentProjectPending;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(activeProject?.name ?? '新家记'),
        actions: [
          if (projState.projects.length > 1)
            PopupMenuButton<String>(
              tooltip: '切换项目',
              icon: const Icon(Icons.swap_horiz),
              onSelected: (id) => ref
                  .read(projectControllerProvider.notifier)
                  .selectProject(id),
              itemBuilder: (ctx) => [
                for (final p in projState.projects)
                  PopupMenuItem<String>(
                    value: p.id,
                    child: Text(
                      p.id == activeProject?.id ? '✓ ${p.name}' : p.name,
                    ),
                  ),
              ],
            ),
          IconButton(
            tooltip: '刷新',
            onPressed: () =>
                ref.read(recordControllerProvider.notifier).reconnectAndSync(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(recordControllerProvider.notifier).reconnectAndSync(),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (projState.revokedNotice != null) ...[
                  Card.outlined(
                    child: ListTile(
                      leading: Icon(Icons.info_outline, color: cs.error),
                      title: Text(projState.revokedNotice!),
                      trailing: IconButton(
                        onPressed: () => ref
                            .read(projectControllerProvider.notifier)
                            .clearRevokedNotice(),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                // 当前项目与成员概览
                if (activeProject != null)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        avatar: const Icon(Icons.home_outlined, size: 18),
                        label: Text(
                          '${activeProject.name} · ${activeProject.roleLabel}',
                        ),
                      ),
                      if (projState.members.isNotEmpty)
                        Text(
                          '共 ${projState.members.length} 位成员',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      if (siteState.unresolvedIssueCount > 0)
                        ActionChip(
                          avatar: Icon(
                            Icons.build_circle_outlined,
                            size: 18,
                            color: cs.error,
                          ),
                          label: Text(
                            '待整改 ${siteState.unresolvedIssueCount} 项',
                          ),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const SitePage(initialTab: 2),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                // 仅家庭成员可见预算概览；无数据时不显示空卡片
                if (hasBudgetData) ...[
                  const SizedBox(height: 14),
                  Card.outlined(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => context.go('/finance'),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Wrap(
                          spacing: 24,
                          runSpacing: 8,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '可用余额',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  formatYuanFromCents(
                                    budget.availableBalanceCents,
                                    emptyLabel: '未设上限',
                                  ),
                                  style: tt.titleMedium?.copyWith(
                                    color:
                                        (budget.availableBalanceCents ?? 0) < 0
                                        ? cs.error
                                        : cs.onSurface,
                                  ),
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '已付净额',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  formatYuanFromCents(budget.netPaidCents),
                                  style: tt.titleMedium,
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '预计结余',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  formatYuanFromCents(
                                    budget.projectedBalanceCents,
                                    emptyLabel: '未设上限',
                                  ),
                                  style: tt.titleMedium?.copyWith(
                                    color:
                                        (budget.projectedBalanceCents ?? 0) < 0
                                        ? cs.error
                                        : cs.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // 快捷操作入口（严格按角色权限显隐）
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    if (canWrite)
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ComposeRecordPage(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: Text(
                          recState.composeDraft.isEmpty ? '随手拍' : '继续编辑草稿',
                        ),
                      ),
                    if (isFamily) ...[
                      FilledButton.tonalIcon(
                        onPressed: () => showAddTransactionDialog(context, ref),
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('记一笔'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => showCreateItemDialog(context, ref),
                        icon: const Icon(Icons.add_shopping_cart_outlined),
                        label: const Text('加物品'),
                      ),
                    ],
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const SitePage(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('施工与验收'),
                    ),
                    if (activeProject?.isOwner == true)
                      OutlinedButton.icon(
                        onPressed: () => _quickCreateInvite(
                          context,
                          ref,
                          role: 'family_admin',
                          roleLabel: '家庭管理员',
                        ),
                        icon: const Icon(Icons.person_add_alt_1_outlined),
                        label: const Text('邀请家人'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => showJoinInviteDialog(context, ref),
                      icon: const Icon(Icons.key_outlined),
                      label: const Text('加入其他项目'),
                    ),
                  ],
                ),
                // 当前节点最优先 4 条待办
                if (topTasks.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(child: Text('当前优先待办', style: tt.titleMedium)),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const SitePage(initialTab: 0),
                            ),
                          );
                        },
                        child: const Text('查看全部'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Card.outlined(
                    child: Column(
                      children: [
                        for (int i = 0; i < topTasks.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          CheckboxListTile(
                            value: topTasks[i].isDone,
                            onChanged: isFamily
                                ? (_) => ref
                                      .read(siteControllerProvider.notifier)
                                      .toggleTask(topTasks[i])
                                : null,
                            title: Text(topTasks[i].title),
                            subtitle:
                                topTasks[i].stageName.isNotEmpty ||
                                    topTasks[i].dueDate.isNotEmpty
                                ? Text(
                                    [
                                      if (topTasks[i].stageName.isNotEmpty)
                                        topTasks[i].stageName,
                                      if (topTasks[i].dueDate.isNotEmpty)
                                        '截止 ${topTasks[i].dueDate}',
                                    ].join(' · '),
                                  )
                                : null,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                // 暂未发出提醒
                if (pending.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Card.outlined(
                    color: cs.errorContainer.withValues(alpha: 0.35),
                    child: ListTile(
                      leading: Icon(Icons.cloud_off_outlined, color: cs.error),
                      title: Text('有 ${pending.length} 条记录暂未发出'),
                      subtitle: const Text('网络恢复后，可到「记录」页一键重发'),
                      trailing: TextButton(
                        onPressed: () => context.go('/records'),
                        child: const Text('去重发'),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(child: Text('最近记录', style: tt.titleMedium)),
                    TextButton(
                      onPressed: () => context.go('/records'),
                      child: const Text('查看全部'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (recState.isLoading && recentRecords.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (recentRecords.isEmpty)
                  Card.outlined(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('还没有装修现场记录', style: tt.titleSmall),
                          const SizedBox(height: 6),
                          Text(
                            canWrite
                                ? '逛建材市场或跑工地时，拍一张照片或记一句话，项目成员会及时看到。'
                                : '当前暂无共享给访客的施工记录。',
                            style: tt.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          if (canWrite) ...[
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const ComposeRecordPage(),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.add_a_photo_outlined),
                              label: const Text('去记第一条'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                else
                  for (final rec in recentRecords)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: RecordSummaryCard(
                        record: rec,
                        onTap: () {
                          ref
                              .read(recordControllerProvider.notifier)
                              .selectRecord(rec.id);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  RecordDetailPage(recordId: rec.id),
                            ),
                          );
                        },
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
