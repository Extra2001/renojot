import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/records/compose_record_page.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/records/record_detail_view.dart';
import 'package:renojot/features/records/records_page.dart';
import 'package:renojot/features/site/site_controller.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMasterDetail = constraints.maxWidth >= 960;

        Widget buildFeed() => RefreshIndicator(
          onRefresh: () =>
              ref.read(recordControllerProvider.notifier).reconnectAndSync(),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  if (projState.revokedNotice != null) ...[
                    Card.filled(
                      margin: EdgeInsets.zero,
                      color: cs.errorContainer.withValues(alpha: 0.45),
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
                  if (siteState.unresolvedIssueCount > 0) ...[
                    Card.filled(
                      margin: EdgeInsets.zero,
                      color: cs.errorContainer.withValues(alpha: 0.45),
                      child: ListTile(
                        leading: Icon(
                          Icons.build_circle_outlined,
                          color: cs.error,
                        ),
                        title: Text('待整改 ${siteState.unresolvedIssueCount} 项'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.go('/site?tab=2'),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // 仅家庭成员可见预算概览；突出单一主指标
                  if (hasBudgetData) ...[
                    _HomeBudgetSummaryCard(
                      budget: budget,
                      onTap: () => context.go('/finance'),
                    ),
                    const SizedBox(height: 16),
                  ],
                  // 当前节点最优先 4 条待办
                  if (topTasks.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(child: Text('当前优先待办', style: tt.titleMedium)),
                        TextButton(
                          onPressed: () => context.go('/site?tab=0'),
                          child: const Text('查看全部'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Card.outlined(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (int i = 0; i < topTasks.length; i++) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                              ),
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
                    const SizedBox(height: 20),
                  ],
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('现场记录', style: tt.titleMedium),
                  ),
                  RecordTimelineSection(
                    recState: recState,
                    members: projState.members,
                    isMasterDetail: isMasterDetail,
                    canWrite: canWrite,
                  ),
                ],
              ),
            ),
          ),
        );

        return Scaffold(
          appBar: AppBar(
            title: projState.projects.length > 1 && activeProject != null
                ? PopupMenuButton<String>(
                    tooltip: '切换项目',
                    onSelected: (id) => ref
                        .read(projectControllerProvider.notifier)
                        .selectProject(id),
                    itemBuilder: (ctx) => [
                      for (final p in projState.projects)
                        PopupMenuItem<String>(
                          value: p.id,
                          child: Text(
                            p.id == activeProject.id ? '✓ ${p.name}' : p.name,
                          ),
                        ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            activeProject.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  )
                : Text(activeProject?.name ?? '新家记'),
            actions: [
              IconButton(
                tooltip: '刷新',
                onPressed: () => ref
                    .read(recordControllerProvider.notifier)
                    .reconnectAndSync(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          floatingActionButton: canWrite
              ? FloatingActionButton.extended(
                  heroTag: 'fab_home',
                  onPressed: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ComposeRecordPage(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text(recState.composeDraft.isEmpty ? '随手拍' : '继续草稿'),
                )
              : null,
          body: isMasterDetail
              ? Row(
                  children: [
                    SizedBox(width: 440, child: buildFeed()),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: recState.selectedRecord == null
                          ? const Center(child: Text('选择左侧一条记录查看详情与原图'))
                          : RecordDetailView(
                              key: ValueKey(recState.selectedRecord!.id),
                              record: recState.selectedRecord!,
                            ),
                    ),
                  ],
                )
              : buildFeed(),
        );
      },
    );
  }
}

class _HomeBudgetSummaryCard extends StatelessWidget {
  const _HomeBudgetSummaryCard({required this.budget, required this.onTap});

  final dynamic budget;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final hasCap = budget.budgetCapCents != null;
    final primaryLabel = hasCap ? '预计结余' : '已付净额';
    final int primaryCents = hasCap
        ? (budget.projectedBalanceCents ?? 0)
        : budget.netPaidCents;

    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    primaryLabel,
                    style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                formatYuanFromCents(primaryCents),
                style: tt.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: hasCap && primaryCents < 0 ? cs.error : cs.onSurface,
                ),
              ),
              if (hasCap) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 24,
                  runSpacing: 6,
                  children: [
                    _MiniBudgetStat(
                      label: '可用余额',
                      value: formatYuanFromCents(budget.availableBalanceCents),
                      isNegative: (budget.availableBalanceCents ?? 0) < 0,
                    ),
                    _MiniBudgetStat(
                      label: '已付净额',
                      value: formatYuanFromCents(budget.netPaidCents),
                    ),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 4),
                Text(
                  '未设预算上限',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniBudgetStat extends StatelessWidget {
  const _MiniBudgetStat({
    required this.label,
    required this.value,
    this.isNegative = false,
  });

  final String label;
  final String value;
  final bool isNegative;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        Text(label, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        Text(
          value,
          style: tt.labelLarge?.copyWith(
            color: isNegative ? cs.error : cs.onSurface,
          ),
        ),
      ],
    );
  }
}
