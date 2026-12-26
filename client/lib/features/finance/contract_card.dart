part of 'finance_page.dart';

Future<void> _editContractAction(
  BuildContext context,
  WidgetRef ref,
  ProjectContract contract,
) async {
  final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(builder: (_) => _ContractFormPage(contract: contract)),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已保存修改')));
  }
}

Future<void> _deleteContractAction(
  BuildContext context,
  WidgetRef ref,
  ProjectContract contract, {
  bool popOnDeleted = false,
}) async {
  final fin = ref.read(financeControllerProvider);
  final linkedCount = fin.transactions
      .where((t) => t.contractId == contract.id)
      .length;
  if (linkedCount > 0) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('无法删除'),
        content: const Text('该合同已有付款或退款记录，请先删除相关流水。'),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
    return;
  }

  final changeCount = contract.changes.length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('删除这份合同？'),
      content: Text(
        changeCount > 0
            ? '删除后不可恢复，其 $changeCount 张变更单会一并移除，操作将写入操作日志。'
            : '删除后不可恢复，操作将写入操作日志。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(ctx).colorScheme.error,
            foregroundColor: Theme.of(ctx).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('确认删除'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;

  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref
        .read(financeControllerProvider.notifier)
        .deleteContract(contract.id);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(const SnackBar(content: Text('合同已删除')));
    if (popOnDeleted && context.mounted) navigator.pop();
  } on AppError catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

Future<void> _voidContractAction(
  BuildContext context,
  WidgetRef ref,
  ProjectContract contract,
) async {
  final reason = await showVoidConfirmDialog(
    context,
    title: '作废这份合同？',
    message: '作废后不再计入预计支出，已付款保留，待审变更单会撤回。',
    confirmLabel: '作废',
  );
  if (reason == null || !context.mounted) return;
  try {
    await ref
        .read(financeControllerProvider.notifier)
        .voidContract(contract.id, reason: reason);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('合同已作废')));
    }
  } on AppError catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

Future<void> _decideChangeAction(
  BuildContext context,
  WidgetRef ref,
  String contractId,
  String changeId,
  String decision,
) async {
  try {
    await ref
        .read(financeControllerProvider.notifier)
        .decideChange(
          contractId: contractId,
          changeId: changeId,
          decision: decision,
        );
  } on AppError catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

Future<void> _voidChangeAction(
  BuildContext context,
  WidgetRef ref,
  String contractId,
  ContractChangeOrder ch,
) async {
  final pending = ch.isPending;
  final reason = await showVoidConfirmDialog(
    context,
    title: pending ? '撤回这份变更单？' : '作废这份变更单？',
    message: pending ? '撤回后不再生效，记录保留。' : '作废后差额不再计入合同总价，记录保留。',
    confirmLabel: pending ? '撤回' : '作废',
  );
  if (reason == null || !context.mounted) return;
  try {
    await ref
        .read(financeControllerProvider.notifier)
        .voidChange(contractId: contractId, changeId: ch.id, reason: reason);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(pending ? '变更单已撤回' : '变更单已作废')));
    }
  } on AppError catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class _ContractCard extends StatelessWidget {
  const _ContractCard({required this.contract});
  final ProjectContract contract;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final pendingCount = contract.changes.where((c) => c.isPending).length;
    final totalCents = contract.rowBudget.expectedTotalCents;
    final paidCents = contract.rowBudget.netPaidCents;
    final remainingCents = contract.rowBudget.remainingReserveCents;
    final hasChangeDelta =
        !contract.isCancelled &&
        totalCents != null &&
        totalCents != contract.baseAmountCents;
    final progress =
        (!contract.isCancelled && totalCents != null && totalCents > 0)
        ? (paidCents / totalCents).clamp(0.0, 1.0)
        : null;

    final subtitleParts = <String>[
      if (contract.vendorName.isNotEmpty) contract.vendorName,
      if (contract.isCancelled) contractStatusLabel(contract.status),
    ];

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openContractDetailPage(context, contract),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 顶行：左侧合同名 + 副标，右侧金额（互不挤压且贴右对齐）
                  LayoutBuilder(
                    builder: (context, constraints) => Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                contract.title,
                                style: tt.titleSmall?.copyWith(
                                  color: contract.isCancelled
                                      ? cs.onSurfaceVariant
                                      : cs.onSurface,
                                  decoration: contract.isCancelled
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (subtitleParts.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitleParts.join(' · '),
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.45,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              formatYuanFromCents(totalCents),
                              style: tt.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: contract.isCancelled
                                    ? cs.onSurfaceVariant
                                    : cs.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 进度条（仅有效合同展示）
                  if (progress != null) ...[
                    const SizedBox(height: 10),
                    ExcludeSemantics(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 4,
                          backgroundColor: cs.surfaceContainerHighest,
                        ),
                      ),
                    ),
                  ],
                  // 对齐的金额明细行（消灭中点换行与重复基础价）
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (contract.isCancelled) ...[
                        Expanded(
                          child: _ContractStat(
                            label: '原合同价',
                            value: formatYuanFromCents(
                              contract.baseAmountCents,
                            ),
                          ),
                        ),
                        Expanded(
                          child: _ContractStat(
                            label: '已付',
                            value: formatYuanFromCents(paidCents),
                          ),
                        ),
                      ] else ...[
                        Expanded(
                          child: _ContractStat(
                            label: '已付',
                            value: formatYuanFromCents(paidCents),
                          ),
                        ),
                        Expanded(
                          child: _ContractStat(
                            label: '待付',
                            value: formatYuanFromCents(remainingCents),
                          ),
                        ),
                        if (hasChangeDelta)
                          Expanded(
                            child: _ContractStat(
                              label: '基础价',
                              value: formatYuanFromCents(
                                contract.baseAmountCents,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                  if (contract.softFurnishingAllowanceCents > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '含软装额度 ${formatYuanFromCents(contract.softFurnishingAllowanceCents)}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            // 变更单入口（详情页查看完整变更单）
            if (contract.changes.isNotEmpty) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        pendingCount > 0
                            ? '变更单 ${contract.changes.length} · 待审 $pendingCount'
                            : '变更单 ${contract.changes.length}',
                        style: tt.labelLarge?.copyWith(
                          color: pendingCount > 0
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: cs.onSurfaceVariant,
                    ),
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

class _ContractStat extends StatelessWidget {
  const _ContractStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: tt.bodyMedium),
        ),
      ],
    );
  }
}

class _ChangeOrderRow extends StatelessWidget {
  const _ChangeOrderRow({
    required this.ch,
    required this.contractCancelled,
    required this.onDecide,
    required this.onVoid,
  });

  final ContractChangeOrder ch;
  final bool contractCancelled;
  final ValueChanged<String> onDecide;
  final VoidCallback onVoid;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final muted = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final detailParts = <String>[
      changeStatusLabel(ch.status),
      if (ch.reason.isNotEmpty) ch.reason,
      if (ch.isVoided && ch.voidedByName.isNotEmpty) '${ch.voidedByName}作废',
      if (ch.isVoided && ch.voidReason.isNotEmpty) ch.voidReason,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ch.title,
                  style: ch.isVoided
                      ? tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          decoration: TextDecoration.lineThrough,
                        )
                      : tt.bodyMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                ch.deltaCents >= 0
                    ? '+${formatYuanFromCents(ch.deltaCents)}'
                    : formatYuanFromCents(ch.deltaCents),
                style: tt.labelLarge?.copyWith(
                  color: ch.isVoided
                      ? cs.onSurfaceVariant
                      : ch.deltaCents > 0
                      ? cs.error
                      : cs.primary,
                  decoration: ch.isVoided ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(child: Text(detailParts.join(' · '), style: muted)),
              if (ch.isPending && !contractCancelled) ...[
                _CompactActionButton(
                  tooltip: '批准变更',
                  icon: Icons.check,
                  onPressed: () => onDecide('approved'),
                ),
                _CompactActionButton(
                  tooltip: '拒绝变更',
                  icon: Icons.close,
                  onPressed: () => onDecide('rejected'),
                ),
                _CompactActionButton(
                  tooltip: '撤回变更',
                  icon: Icons.undo,
                  onPressed: onVoid,
                ),
              ],
              if (ch.isApproved && !contractCancelled)
                _CompactActionButton(
                  tooltip: '作废变更单',
                  icon: Icons.block,
                  onPressed: onVoid,
                ),
            ],
          ),
          if (ch.originalPlan.isNotEmpty || ch.proposedPlan.isNotEmpty)
            Text('${ch.originalPlan} → ${ch.proposedPlan}', style: muted),
        ],
      ),
    );
  }
}
