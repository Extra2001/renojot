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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeProject = ref.watch(projectControllerProvider).activeProject;
    final fin = ref.watch(financeControllerProvider);
    final budget = fin.budget;
    final visible = fin.visibleTransactions;
    final contracts = fin.contracts;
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
                const SizedBox(height: 20),

                // 装修合同与变更单（仅家庭成员可见）
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('装修合同与变更单', style: tt.titleMedium),
                    FilledButton.tonalIcon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const _AddContractDialog(),
                      ),
                      icon: const Icon(Icons.description_outlined),
                      label: const Text('新增合同'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (contracts.isEmpty)
                  Card.outlined(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        '如签有整装、半包或设计合同，可在此录入合同价与软装额度，已批准变更单会自动计入预计最终支出且不重复计费。',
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
                            '付定金、付合同分期、付尾款或收到降价退款时记一笔，账本会自动汇总余额与预计结余。',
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

class _ContractCard extends ConsumerWidget {
  const _ContractCard({required this.contract});
  final ProjectContract contract;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(contract.title, style: tt.titleSmall),
                if (contract.vendorName.isNotEmpty)
                  Text(
                    contract.vendorName,
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _MetricTile(
                  label: '合同基础价',
                  value: formatYuanFromCents(contract.baseAmountCents),
                ),
                _MetricTile(
                  label: '含批准变更总价',
                  value: formatYuanFromCents(
                    contract.rowBudget.expectedTotalCents,
                  ),
                ),
                _MetricTile(
                  label: '已付',
                  value: formatYuanFromCents(contract.rowBudget.netPaidCents),
                ),
                _MetricTile(
                  label: '待付预留',
                  value: formatYuanFromCents(
                    contract.rowBudget.remainingReserveCents,
                  ),
                ),
                if (contract.softFurnishingAllowanceCents > 0)
                  _MetricTile(
                    label: '含软装额度',
                    value: formatYuanFromCents(
                      contract.softFurnishingAllowanceCents,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => showAddTransactionDialog(
                    context,
                    ref,
                    initialContractId: contract.id,
                    initialCategory: contract.category.isNotEmpty
                        ? contract.category
                        : '装修合同',
                  ),
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: const Text('记合同付款'),
                ),
                OutlinedButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _AddChangeDialog(contract: contract),
                  ),
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: const Text('发起变更单'),
                ),
              ],
            ),
            if (contract.changes.isNotEmpty) ...[
              const Divider(height: 20),
              Text('变更单记录', style: tt.labelLarge),
              const SizedBox(height: 6),
              for (final ch in contract.changes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(ch.title, style: tt.bodyMedium),
                                Text(
                                  ch.deltaCents >= 0
                                      ? '+${formatYuanFromCents(ch.deltaCents)}'
                                      : formatYuanFromCents(ch.deltaCents),
                                  style: tt.labelLarge?.copyWith(
                                    color: ch.deltaCents > 0
                                        ? cs.error
                                        : cs.primary,
                                  ),
                                ),
                                Text(
                                  changeStatusLabel(ch.status),
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            if (ch.originalPlan.isNotEmpty ||
                                ch.proposedPlan.isNotEmpty)
                              Text(
                                '${ch.originalPlan} → ${ch.proposedPlan}',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            if (ch.reason.isNotEmpty)
                              Text(
                                '原因：${ch.reason}',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (ch.status == 'pending') ...[
                        TextButton(
                          onPressed: () async {
                            try {
                              await ref
                                  .read(financeControllerProvider.notifier)
                                  .decideChange(
                                    contractId: contract.id,
                                    changeId: ch.id,
                                    decision: 'approved',
                                  );
                            } on AppError catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.message)),
                                );
                              }
                            }
                          },
                          child: const Text('批准'),
                        ),
                        TextButton(
                          onPressed: () async {
                            try {
                              await ref
                                  .read(financeControllerProvider.notifier)
                                  .decideChange(
                                    contractId: contract.id,
                                    changeId: ch.id,
                                    decision: 'rejected',
                                  );
                            } on AppError catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.message)),
                                );
                              }
                            }
                          },
                          child: Text('拒绝', style: TextStyle(color: cs.error)),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditBudgetCapDialog extends ConsumerStatefulWidget {
  const _EditBudgetCapDialog({required this.currentCapCents});
  final int? currentCapCents;

  @override
  ConsumerState<_EditBudgetCapDialog> createState() =>
      _EditBudgetCapDialogState();
}

class _EditBudgetCapDialogState extends ConsumerState<_EditBudgetCapDialog> {
  late final TextEditingController _controller;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.currentCapCents == null
          ? ''
          : (widget.currentCapCents! / 100).toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final cents = parseYuanInputToCents(_controller.text);
    if (cents != null && cents < 0) {
      setState(() => _err = '请输入有效金额（最多两位小数）');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref.read(financeControllerProvider.notifier).updateBudgetCap(cents);
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('设置项目预算上限'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('预算上限用于核算可用余额与预计结余，留空表示暂未设限。'),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autofocus: true,
              decoration: InputDecoration(
                labelText: '总预算上限（元）',
                hintText: '例如：215000',
                prefixText: '¥ ',
                border: const OutlineInputBorder(),
                errorText: _err,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _AddContractDialog extends ConsumerStatefulWidget {
  const _AddContractDialog();

  @override
  ConsumerState<_AddContractDialog> createState() => _AddContractDialogState();
}

class _AddContractDialogState extends ConsumerState<_AddContractDialog> {
  final _titleCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _baseCtrl = TextEditingController();
  final _softCtrl = TextEditingController();
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _vendorCtrl.dispose();
    _baseCtrl.dispose();
    _softCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入合同名称');
      return;
    }
    final baseCents = parseYuanInputToCents(_baseCtrl.text);
    if (baseCents == null || baseCents < 0) {
      setState(() => _err = '请输入有效的合同基础金额');
      return;
    }
    final softCents = parseYuanInputToCents(_softCtrl.text) ?? 0;
    if (softCents < 0) {
      setState(() => _err = '软装额度不能为负数');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .createContract(
            title: title,
            vendorName: _vendorCtrl.text.trim(),
            baseAmountCents: baseCents,
            softFurnishingAllowanceCents: softCents,
          );
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新增装修合同'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '合同名称',
                  hintText: '例如：整装施工合同、设计合同',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _vendorCtrl,
                decoration: const InputDecoration(
                  labelText: '签约方（选填）',
                  hintText: '例如：XX 装饰公司',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _baseCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '合同基础价（元）',
                  hintText: '例如：156000',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _softCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '内含软装/包内额度（元，选填）',
                  hintText: '如 35000，包内不重复计入预算',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_err != null) ...[
                const SizedBox(height: 10),
                Text(
                  _err!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _AddChangeDialog extends ConsumerStatefulWidget {
  const _AddChangeDialog({required this.contract});
  final ProjectContract contract;

  @override
  ConsumerState<_AddChangeDialog> createState() => _AddChangeDialogState();
}

class _AddChangeDialogState extends ConsumerState<_AddChangeDialog> {
  final _titleCtrl = TextEditingController();
  final _origCtrl = TextEditingController();
  final _propCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final _deltaCtrl = TextEditingController();
  bool _isIncrease = true;
  bool _saving = false;
  String? _err;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _origCtrl.dispose();
    _propCtrl.dispose();
    _reasonCtrl.dispose();
    _deltaCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _err = '请输入变更项标题');
      return;
    }
    final absCents = parseYuanInputToCents(_deltaCtrl.text);
    if (absCents == null || absCents < 0) {
      setState(() => _err = '请输入有效的价差金额');
      return;
    }
    final delta = _isIncrease ? absCents : -absCents;
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      await ref
          .read(financeControllerProvider.notifier)
          .createChange(
            contractId: widget.contract.id,
            title: title,
            originalPlan: _origCtrl.text.trim(),
            proposedPlan: _propCtrl.text.trim(),
            reason: _reasonCtrl.text.trim(),
            deltaCents: delta,
          );
      if (mounted) Navigator.of(context).pop();
    } on AppError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('发起变更单 · ${widget.contract.title}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '变更事项',
                  hintText: '例如：全屋水电升级大管径',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('增项（+）')),
                  ButtonSegment(value: false, label: Text('减项（-）')),
                ],
                selected: {_isIncrease},
                onSelectionChanged: (v) =>
                    setState(() => _isIncrease = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _deltaCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '价差金额（元）',
                  hintText: '例如：7000',
                  prefixText: '¥ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _origCtrl,
                decoration: const InputDecoration(
                  labelText: '原方案（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _propCtrl,
                decoration: const InputDecoration(
                  labelText: '变更后方案（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reasonCtrl,
                decoration: const InputDecoration(
                  labelText: '变更原因（选填）',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_err != null) ...[
                const SizedBox(height: 10),
                Text(
                  _err!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: const Text('提交变更单'),
        ),
      ],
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
