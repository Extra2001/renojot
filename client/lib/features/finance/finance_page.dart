import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/core/errors/app_error.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/core/format/time_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/features/finance/add_transaction_dialog.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';

class FinancePage extends ConsumerWidget {
  const FinancePage({super.key});

  Future<void> _editBudgetCap(
    BuildContext context,
    WidgetRef ref,
    int? currentCapCents,
  ) async {
    final controller = TextEditingController(
      text: currentCapCents == null
          ? ''
          : (currentCapCents / 100).toStringAsFixed(2),
    );
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('设置项目预算上限'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('预算上限用于核算可用余额与预计结余，留空表示暂未设限。'),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: '总预算上限（元）',
                    hintText: '例如：43458',
                    prefixText: '¥ ',
                    border: const OutlineInputBorder(),
                    errorText: err,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final cents = parseYuanInputToCents(controller.text);
                if (cents != null && cents < 0) {
                  setDialogState(() => err = '请输入有效金额（最多两位小数）');
                  return;
                }
                try {
                  await ref
                      .read(financeControllerProvider.notifier)
                      .updateBudgetCap(cents);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } on AppError catch (e) {
                  setDialogState(() => err = e.message);
                }
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final fin = ref.watch(financeControllerProvider);
    final budget = fin.budget;
    final visible = fin.visibleTransactions;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          activeProject == null ? '账本' : '账本 · ${activeProject.name}',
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
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              budget.budgetCapCents == null
                                  ? '总预算上限：未设置'
                                  : '总预算上限：${formatYuanFromCents(budget.budgetCapCents)}',
                              style: tt.titleMedium,
                            ),
                            TextButton.icon(
                              onPressed: () => _editBudgetCap(
                                context,
                                ref,
                                budget.budgetCapCents,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: Text(
                                budget.budgetCapCents == null ? '设置上限' : '调整上限',
                              ),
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
                            '另有待退金额 ${formatYuanFromCents(budget.pendingRefundCents)}（到账后才会扣减已付净额）',
                            style: tt.bodySmall?.copyWith(color: cs.primary),
                          ),
                        ],
                        if (budget.estimateIncomplete) ...[
                          const SizedBox(height: 8),
                          Text(
                            '估算不完整：还有 ${budget.estimateIncompleteCount} 项自购物品未填预算或成交价，预计结余暂未计入这些项目。',
                            style: tt.bodySmall?.copyWith(color: cs.error),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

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
                            '付定金、付尾款或收到降价退款时记一笔，账本会自动汇总余额与预计结余。',
                            style: tt.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: () =>
                                showAddTransactionDialog(context, ref),
                            icon: const Icon(Icons.add),
                            label: const Text('去记第一笔'),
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
                            backgroundColor: tx.isRefund
                                ? cs.primaryContainer
                                : cs.secondaryContainer,
                            child: Icon(
                              tx.isRefund
                                  ? Icons.keyboard_return
                                  : Icons.payments_outlined,
                            ),
                          ),
                          title: Text(
                            tx.itemName.isNotEmpty
                                ? tx.itemName
                                : (tx.note.isNotEmpty ? tx.note : '未关联支出'),
                          ),
                          subtitle: Text(
                            [
                              tx.isRefund
                                  ? (tx.isPendingRefund ? '退款（待退）' : '退款（已到账）')
                                  : paymentStageLabel(tx.paymentStage),
                              if (tx.category.isNotEmpty) tx.category,
                              tx.authorName,
                              formatLocalDateTime(tx.occurredAt),
                              if (tx.note.isNotEmpty && tx.itemName.isNotEmpty)
                                tx.note,
                            ].join(' · '),
                          ),
                          trailing: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                tx.isRefund
                                    ? '+${formatYuanFromCents(tx.amountCents)}'
                                    : '-${formatYuanFromCents(tx.amountCents)}',
                                style: tt.titleSmall?.copyWith(
                                  color: tx.isRefund
                                      ? cs.primary
                                      : cs.onSurface,
                                ),
                              ),
                              if (tx.isPendingRefund)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                  ),
                                  onPressed: () => ref
                                      .read(financeControllerProvider.notifier)
                                      .settleRefund(tx.id),
                                  child: const Text('标记已到账'),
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
