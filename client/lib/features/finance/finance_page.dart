import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/core/widgets/app_sheet.dart';
import 'package:renojot/core/widgets/horizontal_tag_selector.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/finance/add_transaction_page.dart';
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
    await showAppSheet<void>(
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
      await showAppSheet<void>(
        context: context,
        builder: (ctx) => AppSheetBody(
          title: '账本流水 CSV 导出',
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
          child: SelectableText(csv, style: Theme.of(ctx).textTheme.bodySmall),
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
    final dayGroups = <String, List<LedgerTransaction>>{};
    for (final tx in visible) {
      final day = _splitLocalStamp(tx.occurredAt).day;
      dayGroups.putIfAbsent(day, () => []).add(tx);
    }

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
        onPressed: () => openAddTransactionPage(context),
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
                      onPressed: () => showAppSheet<void>(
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
                HorizontalTagSelector<String?>(
                  items: const [
                    TagItem<String?>(null, '全部'),
                    TagItem<String?>('expense', '支出'),
                    TagItem<String?>('refund', '退款'),
                  ],
                  selected: fin.filterTxType,
                  onSelected: (v) => ref
                      .read(financeControllerProvider.notifier)
                      .setFilterTxType(v),
                ),
                if (fin.categories.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  HorizontalTagSelector<String>(
                    items: [
                      for (final cat in fin.categories)
                        TagItem<String>(cat, cat),
                    ],
                    selected: fin.filterCategory,
                    deselectable: true,
                    onSelected: (v) => ref
                        .read(financeControllerProvider.notifier)
                        .setFilterCategory(v),
                  ),
                ],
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
                  for (final entry in dayGroups.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TransactionDayCard(
                        dayLabel: entry.key,
                        transactions: entry.value,
                        onSettleRefund: (tx) => _settleRefund(context, ref, tx),
                        onReverse: (tx) =>
                            _reverseTransaction(context, ref, tx),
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

({String day, String time}) _splitLocalStamp(String rawUtc) {
  final stamp = formatLocalDateTime(rawUtc);
  final idx = stamp.lastIndexOf(' ');
  if (idx <= 0) return (day: stamp, time: '');
  return (day: stamp.substring(0, idx), time: stamp.substring(idx + 1));
}

class _TransactionDayCard extends StatelessWidget {
  const _TransactionDayCard({
    required this.dayLabel,
    required this.transactions,
    required this.onSettleRefund,
    required this.onReverse,
  });

  final String dayLabel;
  final List<LedgerTransaction> transactions;
  final ValueChanged<LedgerTransaction> onSettleRefund;
  final ValueChanged<LedgerTransaction> onReverse;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            child: Row(
              children: [
                Expanded(child: Text(dayLabel, style: tt.titleSmall)),
                Text(
                  '${transactions.length} 笔',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (int i = 0; i < transactions.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
            _TransactionRow(
              tx: transactions[i],
              timeLabel: _splitLocalStamp(transactions[i].occurredAt).time,
              onSettleRefund: () => onSettleRefund(transactions[i]),
              onReverse: () => onReverse(transactions[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({
    required this.tx,
    required this.timeLabel,
    required this.onSettleRefund,
    required this.onReverse,
  });

  final LedgerTransaction tx;
  final String timeLabel;
  final VoidCallback onSettleRefund;
  final VoidCallback onReverse;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final title = tx.itemName.isNotEmpty
        ? tx.itemName
        : (tx.note.isNotEmpty ? tx.note : '未关联支出');
    final status = tx.isReversed
        ? '已冲正'
        : tx.isRefund
        ? (tx.isPendingRefund ? '退款（待退）' : '退款（已到账）')
        : paymentStageLabel(tx.paymentStage);
    final primaryMeta = [
      status,
      if (tx.isReversed &&
          tx.reversedByName.isNotEmpty &&
          tx.reversedByName != tx.authorName)
        '${tx.reversedByName}冲正',
      if (tx.category.isNotEmpty) tx.category,
    ].join(' · ');
    final secondaryMeta = [
      if (tx.authorName.isNotEmpty) tx.authorName,
      if (timeLabel.isNotEmpty) timeLabel,
    ].join(' · ');
    final note = tx.itemName.isNotEmpty && tx.note.isNotEmpty ? tx.note : '';
    final reason = tx.isReversed && tx.reverseReason.isNotEmpty
        ? '原因：${tx.reverseReason}'
        : '';
    final muted = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  tx.isRefund ? Icons.keyboard_return : Icons.payments_outlined,
                  size: 18,
                  color: tx.isRefund && !tx.isReversed
                      ? cs.primary
                      : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: tt.titleSmall?.copyWith(
                    color: tx.isReversed ? cs.onSurfaceVariant : null,
                    decoration: tx.isReversed
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tx.isRefund
                    ? '+${formatYuanFromCents(tx.amountCents)}'
                    : '-${formatYuanFromCents(tx.amountCents)}',
                style: tt.titleMedium?.copyWith(
                  color: tx.isReversed
                      ? cs.onSurfaceVariant
                      : tx.isRefund
                      ? cs.primary
                      : cs.onSurface,
                  decoration: tx.isReversed ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        primaryMeta,
                        style: muted,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (secondaryMeta.isNotEmpty)
                        Text(
                          secondaryMeta,
                          style: muted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                if (tx.isPendingRefund && !tx.isReversed)
                  _CompactActionButton(
                    tooltip: '标记已到账',
                    icon: Icons.check_circle_outline,
                    onPressed: onSettleRefund,
                  ),
                if (!tx.isReversed)
                  _CompactActionButton(
                    tooltip: tx.isRefund ? '冲正退款' : '冲正流水',
                    icon: Icons.undo,
                    onPressed: onReverse,
                  ),
              ],
            ),
          ),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 4, 0, 0),
              child: Text(
                note,
                style: muted,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 4, 0, 0),
              child: Text(
                reason,
                style: muted,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}

class _CompactActionButton extends StatelessWidget {
  const _CompactActionButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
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
