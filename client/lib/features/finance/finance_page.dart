import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/core/widgets/app_form_page.dart';
import 'package:renojot/core/widgets/app_sheet.dart';
import 'package:renojot/core/widgets/horizontal_tag_selector.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/features/finance/add_transaction_page.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/finance/reversal_dialog.dart';
import 'package:renojot/features/finance/transaction_detail_page.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';

part 'contract_card.dart';
part 'contract_detail_page.dart';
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
        heroTag: 'fab_finance',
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
                // 预算概览卡：突出单一核心指标，其余收为紧凑次级行
                _BudgetOverviewCard(
                  budget: budget,
                  onEditCap: () =>
                      _editBudgetCap(context, ref, budget.budgetCapCents),
                ),
                const SizedBox(height: 20),

                // 装修合同与变更单（仅家庭成员可见）
                Row(
                  children: [
                    Expanded(child: Text('装修合同', style: tt.titleMedium)),
                    IconButton.filledTonal(
                      tooltip: '新增合同',
                      onPressed: () =>
                          Navigator.of(context, rootNavigator: true).push<void>(
                            MaterialPageRoute(
                              builder: (_) => const _ContractFormPage(),
                            ),
                          ),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (contracts.isEmpty)
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        '暂无合同',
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

                // 收支与分类筛选（合并为一行横向滚动）
                HorizontalTagBar(
                  children: [
                    for (final item in const [
                      TagItem<String?>(null, '全部'),
                      TagItem<String?>('expense', '支出'),
                      TagItem<String?>('refund', '退款'),
                    ])
                      ChoiceChip(
                        label: Text(item.label),
                        selected: fin.filterTxType == item.value,
                        showCheckmark: false,
                        onSelected: (_) => ref
                            .read(financeControllerProvider.notifier)
                            .setFilterTxType(item.value),
                      ),
                    if (fin.categories.isNotEmpty)
                      Container(
                        width: 1,
                        height: 20,
                        color: cs.outlineVariant.withValues(alpha: 0.6),
                      ),
                    for (final cat in fin.categories)
                      FilterChip(
                        label: Text(cat),
                        selected: fin.filterCategory == cat,
                        showCheckmark: false,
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
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        '还没有记账流水，点右下角「记一笔」。',
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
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
                        onOpen: (tx) => openTransactionDetailPage(context, tx),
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

class _BudgetOverviewCard extends StatelessWidget {
  const _BudgetOverviewCard({required this.budget, required this.onEditCap});

  final ProjectBudgetSummary budget;
  final VoidCallback onEditCap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final hasCap = budget.budgetCapCents != null;
    final primaryLabel = hasCap ? '预计结余' : '已付净额';
    final primaryCents = hasCap
        ? (budget.projectedBalanceCents ?? 0)
        : budget.netPaidCents;

    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        primaryLabel,
                        style: tt.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatYuanFromCents(primaryCents),
                          style: tt.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: hasCap && primaryCents < 0
                                ? cs.error
                                : cs.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                hasCap
                    ? IconButton(
                        tooltip: '调整预算上限',
                        onPressed: onEditCap,
                        icon: const Icon(Icons.edit_outlined),
                      )
                    : TextButton(
                        onPressed: onEditCap,
                        child: const Text('设上限'),
                      ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 20,
              runSpacing: 10,
              children: [
                if (hasCap)
                  _MetricTile(
                    label: '总预算上限',
                    value: formatYuanFromCents(budget.budgetCapCents),
                  ),
                if (hasCap)
                  _MetricTile(
                    label: '已付净额',
                    value: formatYuanFromCents(budget.netPaidCents),
                  ),
                if (hasCap)
                  _MetricTile(
                    label: '可用余额',
                    value: formatYuanFromCents(budget.availableBalanceCents),
                    isNegative: (budget.availableBalanceCents ?? 0) < 0,
                  ),
                _MetricTile(
                  label: '尚需预留',
                  value: formatYuanFromCents(budget.remainingReserveCents),
                ),
                _MetricTile(
                  label: '预计最终支出',
                  value: formatYuanFromCents(budget.projectedFinalSpendCents),
                ),
              ],
            ),
            if (budget.pendingRefundCents > 0) ...[
              const SizedBox(height: 10),
              Text(
                '待退 ${formatYuanFromCents(budget.pendingRefundCents)}',
                style: tt.bodySmall?.copyWith(color: cs.primary),
              ),
            ],
            if (budget.estimateIncomplete) ...[
              const SizedBox(height: 6),
              Text(
                '还有 ${budget.estimateIncompleteCount} 项物品缺价，未计入预计支出',
                style: tt.bodySmall?.copyWith(color: cs.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TransactionDayCard extends StatelessWidget {
  const _TransactionDayCard({
    required this.dayLabel,
    required this.transactions,
    required this.onOpen,
  });

  final String dayLabel;
  final List<LedgerTransaction> transactions;
  final ValueChanged<LedgerTransaction> onOpen;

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
              onOpen: () => onOpen(transactions[i]),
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
    required this.onOpen,
  });

  final LedgerTransaction tx;
  final String timeLabel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final title = tx.itemName.isNotEmpty
        ? tx.itemName
        : (tx.note.isNotEmpty ? tx.note : '未关联支出');
    final stageText = tx.isReversed
        ? '已冲正'
        : tx.isRefund
        ? (tx.isPendingRefund ? '待退' : '已退')
        : '';
    final showNote =
        tx.itemName.isNotEmpty &&
        tx.note.trim().isNotEmpty &&
        tx.note.trim() != title;

    final metaParts = <String>[
      if (stageText.isNotEmpty) stageText,
      if (tx.authorName.isNotEmpty) tx.authorName,
      if (timeLabel.isNotEmpty) timeLabel,
    ];
    final reason = tx.isReversed && tx.reverseReason.isNotEmpty
        ? '原因：${tx.reverseReason}'
        : '';
    final muted = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);

    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: tt.titleSmall?.copyWith(
                      color: tx.isReversed ? cs.onSurfaceVariant : null,
                      decoration: tx.isReversed
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  tx.isRefund
                      ? '+${formatYuanFromCents(tx.amountCents)}'
                      : '-${formatYuanFromCents(tx.amountCents)}',
                  style: tt.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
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
              ],
            ),
            const SizedBox(height: 2),
            Text(
              metaParts.join(' · '),
              style: muted,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (showNote)
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Text(
                  tx.note.trim(),
                  style: muted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            if (reason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Text(
                  reason,
                  style: muted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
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
