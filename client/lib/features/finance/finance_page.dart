import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/finance/add_transaction_dialog.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';

part 'contract_card.dart';
part 'finance_dialogs.dart';

class FinancePage extends ConsumerWidget {
  const FinancePage({super.key});

  Future<void> _editBudgetCap(
    BuildContext context,
    WidgetRef ref,
    int? currentCapCents,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EditBudgetCapDialog(currentCapCents: currentCapCents),
    );
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    try {
      final csv = await ref
          .read(financeControllerProvider.notifier)
          .exportCsv();
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('账本流水 CSV 导出'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SelectableText(
                csv,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: csv));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(
                    ctx,
                  ).showSnackBar(const SnackBar(content: Text('已复制账本 CSV 内容')));
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('复制 CSV'),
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

  Future<void> _settleRefund(
    BuildContext context,
    WidgetRef ref,
    LedgerTransaction tx,
  ) async {
    try {
      await ref.read(financeControllerProvider.notifier).settleRefund(tx.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已标记到账')));
      }
    } on AppError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _reverseTransaction(
    BuildContext context,
    WidgetRef ref,
    LedgerTransaction tx,
  ) async {
    final reason = await showVoidConfirmDialog(
      context,
      title: tx.isRefund ? '冲正这笔退款？' : '冲正这笔流水？',
      message: tx.isRefund
          ? '冲正后不再计入账本，原记录保留并写入操作日志。'
          : '冲正后不再计入已付，原记录保留并写入操作日志。',
      confirmLabel: '冲正',
    );
    if (reason == null || !context.mounted) return;
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .reverseTransaction(tx.id, reason: reason);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tx.isRefund ? '退款已冲正' : '流水已冲正')),
        );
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
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final fin = ref.watch(financeControllerProvider);
    final budget = fin.budget;
    final visible = fin.visibleTransactions;
    final contracts = fin.contracts;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isNarrow = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isNarrow || activeProject == null
              ? '账本'
              : '账本 · ${activeProject.name}',
        ),
        actions: [
          IconButton(
            tooltip: '导出账本 CSV',
            onPressed: () => _exportCsv(context, ref),
            icon: const Icon(Icons.download_outlined),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: () =>
                ref.read(financeControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAddTransactionDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('记一笔'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(financeControllerProvider.notifier).refresh();
          await ref.read(itemControllerProvider.notifier).refresh(silent: true);
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                // 预算概览卡
                Card.outlined(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                budget.budgetCapCents == null
                                    ? '总预算上限：未设置'
                                    : '总预算上限：${formatYuanFromCents(budget.budgetCapCents)}',
                                style: tt.titleMedium,
                              ),
                            ),
                            IconButton(
                              tooltip: budget.budgetCapCents == null
                                  ? '设置预算上限'
                                  : '调整预算上限',
                              onPressed: () => _editBudgetCap(
                                context,
                                ref,
                                budget.budgetCapCents,
                              ),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 24,
                          runSpacing: 12,
                          children: [
                            _MetricTile(
                              label: '已付净额',
                              value: formatYuanFromCents(budget.netPaidCents),
                            ),
                            _MetricTile(
                              label: '可用余额',
                              value: formatYuanFromCents(
                                budget.availableBalanceCents,
                                emptyLabel: '请先设上限',
                              ),
                              isNegative:
                                  (budget.availableBalanceCents ?? 0) < 0,
                            ),
                            _MetricTile(
                              label: '尚需预留',
                              value: formatYuanFromCents(
                                budget.remainingReserveCents,
                              ),
                            ),
                            _MetricTile(
                              label: '预计最终支出',
                              value: formatYuanFromCents(
                                budget.projectedFinalSpendCents,
                              ),
                            ),
                            _MetricTile(
                              label: '预计结余',
                              value: formatYuanFromCents(
                                budget.projectedBalanceCents,
                                emptyLabel: '请先设上限',
                              ),
                              isNegative:
                                  (budget.projectedBalanceCents ?? 0) < 0,
                            ),
                          ],
                        ),
                        if (budget.pendingRefundCents > 0) ...[
                          const SizedBox(height: 10),
                          Text(
                            '待退 ${formatYuanFromCents(budget.pendingRefundCents)}，到账后扣减已付',
                            style: tt.bodySmall?.copyWith(color: cs.primary),
                          ),
                        ],
                        if (budget.estimateIncomplete) ...[
                          const SizedBox(height: 8),
                          Text(
                            '还有 ${budget.estimateIncompleteCount} 项物品缺预算或成交价，预计结余未计入。',
                            style: tt.bodySmall?.copyWith(color: cs.error),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // 装修合同与变更单（仅家庭成员可见）
                Row(
                  children: [
                    Expanded(child: Text('装修合同与变更单', style: tt.titleMedium)),
                    IconButton.filledTonal(
                      tooltip: '新增合同',
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const _AddContractDialog(),
                      ),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (contracts.isEmpty)
                  Card.outlined(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        '录入合同价与软装额度，已批准变更单自动计入。',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  for (final c in contracts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ContractCard(contract: c),
                    ),

                const SizedBox(height: 20),
                Text('收支流水', style: tt.titleMedium),
                const SizedBox(height: 8),

                // 收支与分类筛选
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('全部'),
                      selected: fin.filterTxType == null,
                      onSelected: (_) => ref
                          .read(financeControllerProvider.notifier)
                          .setFilterTxType(null),
                    ),
                    FilterChip(
                      label: const Text('支出'),
                      selected: fin.filterTxType == 'expense',
                      onSelected: (_) => ref
                          .read(financeControllerProvider.notifier)
                          .setFilterTxType(
                            fin.filterTxType == 'expense' ? null : 'expense',
                          ),
                    ),
                    FilterChip(
                      label: const Text('退款'),
                      selected: fin.filterTxType == 'refund',
                      onSelected: (_) => ref
                          .read(financeControllerProvider.notifier)
                          .setFilterTxType(
                            fin.filterTxType == 'refund' ? null : 'refund',
                          ),
                    ),
                    for (final cat in fin.categories)
                      FilterChip(
                        label: Text(cat),
                        selected: fin.filterCategory == cat,
                        onSelected: (_) => ref
                            .read(financeControllerProvider.notifier)
                            .setFilterCategory(
                              fin.filterCategory == cat ? null : cat,
                            ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                if (fin.isLoading && visible.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (visible.isEmpty)
                  Card.outlined(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('还没有记账流水', style: tt.titleSmall),
                          const SizedBox(height: 6),
                          Text(
                            '点右下角「记一笔」，记录定金、分期或退款。',
                            style: tt.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final tx in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card.outlined(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: tx.isReversed
                                ? cs.surfaceContainerHighest
                                : tx.isRefund
                                ? cs.primaryContainer
                                : cs.secondaryContainer,
                            child: Icon(
                              tx.isRefund
                                  ? Icons.keyboard_return
                                  : Icons.payments_outlined,
                              color: tx.isReversed ? cs.onSurfaceVariant : null,
                            ),
                          ),
                          title: Text(
                            tx.itemName.isNotEmpty
                                ? tx.itemName
                                : (tx.note.isNotEmpty ? tx.note : '未关联支出'),
                            style: tx.isReversed
                                ? tt.bodyLarge?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    decoration: TextDecoration.lineThrough,
                                  )
                                : null,
                          ),
                          subtitle: Text(
                            [
                              if (tx.isReversed)
                                '已冲正'
                              else if (tx.isRefund)
                                tx.isPendingRefund ? '退款（待退）' : '退款（已到账）'
                              else
                                paymentStageLabel(tx.paymentStage),
                              if (tx.isReversed &&
                                  tx.reversedByName.isNotEmpty &&
                                  tx.reversedByName != tx.authorName)
                                '${tx.reversedByName}冲正',
                              if (tx.category.isNotEmpty) tx.category,
                              tx.authorName,
                              formatLocalDateTime(tx.occurredAt),
                              if (tx.note.isNotEmpty && tx.itemName.isNotEmpty)
                                tx.note,
                              if (tx.isReversed && tx.reverseReason.isNotEmpty)
                                '原因：${tx.reverseReason}',
                            ].join(' · '),
                            style: tx.isReversed
                                ? tt.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  )
                                : null,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                tx.isRefund
                                    ? '+${formatYuanFromCents(tx.amountCents)}'
                                    : '-${formatYuanFromCents(tx.amountCents)}',
                                style: tt.titleSmall?.copyWith(
                                  color: tx.isReversed
                                      ? cs.onSurfaceVariant
                                      : tx.isRefund
                                      ? cs.primary
                                      : cs.onSurface,
                                  decoration: tx.isReversed
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              if (tx.isPendingRefund && !tx.isReversed)
                                IconButton(
                                  tooltip: '标记已到账',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      _settleRefund(context, ref, tx),
                                  icon: const Icon(Icons.check_circle_outline),
                                ),
                              if (!tx.isReversed)
                                IconButton(
                                  tooltip: tx.isRefund ? '冲正退款' : '冲正流水',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () =>
                                      _reverseTransaction(context, ref, tx),
                                  icon: const Icon(Icons.undo),
                                ),
                            ],
                          ),
                        ),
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

class _MetricTile extends StatelessWidget {
  const _MetricTile({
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: tt.titleMedium?.copyWith(
            color: isNegative ? cs.error : cs.onSurface,
          ),
        ),
      ],
    );
  }
}
